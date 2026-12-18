// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IComplianceRegistry} from "./IComplianceRegistry.sol";

/// @notice The only part of ShareSale that SavingsVault needs. Kept tiny on purpose:
///         the vault depends on an interface, never on the whole sale contract.
interface IShareSale {
    /// @notice Buy `shares` for `beneficiary`, paying from msg.sender (an approved vault).
    /// @return cost The exact payment pulled from msg.sender.
    function purchaseFor(uint256 propertyId, address beneficiary, uint256 shares, uint256 maxPayment)
        external
        returns (uint256 cost);

    function quote(uint256 propertyId, uint256 shares) external view returns (uint256);

    function registry() external view returns (IComplianceRegistry);
}
