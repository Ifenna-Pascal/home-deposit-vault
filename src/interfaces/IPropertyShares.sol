// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPropertyShares {
    /// @notice Burns unsold shares held by the sale contract and unlocks rent deposits. Sale contract only.
    function closeOffering() external;
}
