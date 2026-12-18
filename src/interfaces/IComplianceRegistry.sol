// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Minimal view of the approved-wallet list that other contracts read.
interface IComplianceRegistry {
    /// @return true if `user` is approved, the approval has not expired, and the user is not frozen.
    function isApproved(address user) external view returns (bool);

    /// @return true if `user` has been frozen (sanctions, disputes).
    function isFrozen(address user) external view returns (bool);
}
