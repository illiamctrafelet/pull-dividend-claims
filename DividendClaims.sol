// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title DividendClaims
/// @notice Splits deposited ether across shareholders pro rata and lets every
///         holder pull their share on their own schedule.
/// @dev A magnified cumulative per-share index keeps deposits O(1) in the
///      number of holders. Accrued value is settled into `credit` before a
///      share balance changes so nobody loses dividends on a reassignment.
contract DividendClaims {
    /// @notice Fixed-point scale for the cumulative per-share index.
    uint256 public constant MAGNITUDE = 1e18;

    /// @notice Account allowed to assign shares and move the contract out of pause.
    address public admin;

    /// @notice When true, deposits and claims revert while views stay readable.
    bool public paused;

    /// @notice Sum of every assigned share balance.
    uint256 public totalShares;

    /// @notice Dividends per share, scaled by MAGNITUDE, accumulated over time.
    uint256 public accPerShare;

    /// @notice Ether credited to holders and not claimed yet.
    uint256 public reserved;

    /// @notice Ether that arrived while totalShares was zero.
    uint256 public carry;

    /// @notice Share balance per holder.
    mapping(address => uint256) public sharesOf;

    /// @notice Index value at which a holder's credit was last settled.
    mapping(address => uint256) public settledPerShare;

    /// @notice Settled, unclaimed ether per holder.
    mapping(address => uint256) public credit;

    uint256 private _lock = 1;

    /// @notice Emitted when a holder's share balance is set.
    event SharesAssigned(address indexed account, uint256 amount, uint256 totalShares);

    /// @notice Emitted on every deposit, including folded carry.
    event DividendDeposited(address indexed from, uint256 amount, uint256 accPerShare);

    /// @notice Emitted when a holder pulls their dividends.
    event Claimed(address indexed account, uint256 amount, uint256 settledPerShare);

    /// @notice Emitted when the admin role moves.
    event AdminTransferred(address indexed previousAdmin, address indexed nextAdmin);

    /// @notice Emitted when the pause flag flips.
    event PauseSet(bool paused);

    /// @notice Emitted when stranded carry is returned to the admin.
    event CarrySwept(address indexed admin, uint256 amount);

    error NotAdmin();
    error IsPaused();
    error ZeroAddress();
    error LengthMismatch();
    error ZeroAmount();
    error NothingOwed();
    error TransferFailed();
    error Reentrancy();

    modifier onlyAdmin() {
        if (msg.sender != admin) revert NotAdmin();
        _;
    }

    modifier whenLive() {
        if (paused) revert IsPaused();
        _;
    }

    modifier nonReentrant() {
        if (_lock != 1) revert Reentrancy();
        _lock = 2;
        _;
        _lock = 1;
    }

    /// @param admin_ Initial admin, must not be the zero address.
    constructor(address admin_) {
        if (admin_ == address(0)) revert ZeroAddress();
        admin = admin_;
        emit AdminTransferred(address(0), admin_);
    }

    /// @notice Dividends a holder can pull right now.
    /// @param account Holder to inspect.
    /// @return Amount in wei: settled credit plus uncredited accrual.
    function owed(address account) public view returns (uint256) {
        uint256 delta = accPerShare - settledPerShare[account];
        return credit[account] + (sharesOf[account] * delta) / MAGNITUDE;
    }

    /// @notice Batch variant of {owed} for dashboards and scripts.
    /// @param accounts Holders to inspect.
    /// @return amounts One entry per input account.
    function owedBatch(address[] calldata accounts) external view returns (uint256[] memory amounts) {
        amounts = new uint256[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            amounts[i] = owed(accounts[i]);
        }
    }

    /// @notice Fund the pool. Anyone may deposit.
    function deposit() public payable whenLive {
        if (msg.value == 0) revert ZeroAmount();
        if (totalShares == 0) {
            carry += msg.value;
        } else {
            accPerShare += (msg.value * MAGNITUDE) / totalShares;
            reserved += msg.value;
        }
        emit DividendDeposited(msg.sender, msg.value, accPerShare);
    }

    /// @notice Set share balances in bulk. Reassigning settles first.
    /// @param accounts Holders to update.
    /// @param amounts Absolute share balances, same length as `accounts`.
    function assignShares(address[] calldata accounts, uint256[] calldata amounts) external onlyAdmin {
        if (accounts.length != amounts.length) revert LengthMismatch();
        for (uint256 i = 0; i < accounts.length; i++) {
            address account = accounts[i];
            if (account == address(0)) revert ZeroAddress();
            _settle(account);
            uint256 current = sharesOf[account];
            uint256 next = amounts[i];
            if (next == current) continue;
            if (next > current) {
                totalShares += next - current;
            } else {
                totalShares -= current - next;
            }
            sharesOf[account] = next;
            emit SharesAssigned(account, next, totalShares);
        }
        _foldCarry();
    }

    /// @notice Pull everything owed to the caller.
    /// @return amount Wei sent to the caller.
    function claim() external whenLive nonReentrant returns (uint256 amount) {
        amount = owed(msg.sender);
        if (amount == 0) revert NothingOwed();
        credit[msg.sender] = 0;
        settledPerShare[msg.sender] = accPerShare;
        reserved -= amount;
        (bool ok, ) = msg.sender.call{value: amount}("");
        if (!ok) revert TransferFailed();
        emit Claimed(msg.sender, amount, accPerShare);
    }

    /// @notice Flip the pause flag. Views stay readable while paused.
    function setPaused(bool paused_) external onlyAdmin {
        paused = paused_;
        emit PauseSet(paused_);
    }

    /// @notice Hand the admin role to a new account.
    function transferAdmin(address nextAdmin) external onlyAdmin {
        if (nextAdmin == address(0)) revert ZeroAddress();
        emit AdminTransferred(admin, nextAdmin);
        admin = nextAdmin;
    }

    /// @notice Return dividends that arrived before any shares existed.
    /// @return amount Wei sent back to the admin.
    function sweepCarry() external onlyAdmin nonReentrant returns (uint256 amount) {
        amount = carry;
        if (amount == 0) revert NothingOwed();
        carry = 0;
        (bool ok, ) = admin.call{value: amount}("");
        if (!ok) revert TransferFailed();
        emit CarrySwept(admin, amount);
    }

    /// @notice Accept plain transfers as deposits.
    receive() external payable {
        deposit();
    }

    /// @dev Move a holder's accrual into `credit` and pin the index.
    function _settle(address account) internal {
        uint256 delta = accPerShare - settledPerShare[account];
        if (delta != 0) {
            uint256 balance = sharesOf[account];
            if (balance != 0) {
                credit[account] += (balance * delta) / MAGNITUDE;
            }
        }
        settledPerShare[account] = accPerShare;
    }

    /// @dev Push stranded carry into the index once shares exist.
    function _foldCarry() internal {
        uint256 amount = carry;
        if (amount == 0 || totalShares == 0) return;
        carry = 0;
        accPerShare += (amount * MAGNITUDE) / totalShares;
        reserved += amount;
        emit DividendDeposited(address(this), amount, accPerShare);
    }
}
