// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Test-only USDC stand-in. Never deploy to mainnet.
contract MockUSDC is ERC20 {
    constructor() ERC20("Mock USDC", "USDC") {}

    /// @dev Real USDC uses 6 decimals; OpenZeppelin defaults to 18.
    function decimals() public pure override returns (uint8) {
        return 6;
    }

    /// @dev Open mint, no access control: for tests only.
    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}
