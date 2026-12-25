// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @notice Minimal slice of the pool the viewer needs.
interface IDividendClaims {
    function owed(address account) external view returns (uint256);
}

/// @title DividendViewer
/// @notice Read-only helper that batches owed() lookups for dashboards and
///         scripts that would otherwise send one call per holder.
contract DividendViewer {
    /// @notice Read what each account could claim right now.
    /// @param pool Address of the DividendClaims deployment.
    /// @param accounts Holders to inspect.
    /// @return amounts One entry per input account, in the same order.
    function owedMany(address pool, address[] calldata accounts) external view returns (uint256[] memory amounts) {
        IDividendClaims target = IDividendClaims(pool);
        amounts = new uint256[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            amounts[i] = target.owed(accounts[i]);
        }
    }
}
