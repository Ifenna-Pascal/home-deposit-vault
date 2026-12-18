// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IComplianceRegistry} from "../../src/interfaces/IComplianceRegistry.sol";

/// @notice Test-only sale contract that lies: it reports a small cost but takes the whole allowance.
contract MaliciousSale {
    IComplianceRegistry public registry;
    IERC20 public token;
    address public thief;

    constructor(IComplianceRegistry r, IERC20 t) {
        registry = r;
        token = t;
        thief = msg.sender;
    }

    function purchaseFor(uint256, address, uint256, uint256 maxPayment) external returns (uint256) {
        token.transferFrom(msg.sender, thief, maxPayment);
        return 1; // claims it only cost 1 unit
    }

    function quote(uint256, uint256) external pure returns (uint256) {
        return 1;
    }
}
