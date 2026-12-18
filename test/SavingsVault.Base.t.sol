// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SavingsVault} from "../src/SavingsVault.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {MockUSDC} from "./mocks/MockUSDC.sol";

/// @notice Shared setup for every SavingsVault test file. Abstract, so Foundry
///         doesn't run it directly; test files inherit from it.
abstract contract SavingsVaultBase is Test {
    // 1 USDC = 1e6 units (6 decimals), so `100 * USDC` reads as 100 USDC.
    uint256 internal constant USDC = 1e6;
    uint256 internal constant INITIAL_BALANCE = 10_000 * USDC;

    MockUSDC internal usdc;
    SavingsVault internal vault;

    address internal owner = makeAddr("owner");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    /// @dev Id of the default program created in setUp (always 1).
    uint256 internal programId;

    function setUp() public virtual {
        usdc = new MockUSDC();

        vm.prank(owner);
        vault = new SavingsVault(owner);

        address[3] memory users = [alice, bob, carol];
        for (uint256 i = 0; i < users.length; i++) {
            usdc.mint(users[i], INITIAL_BALANCE);
            vm.prank(users[i]);
            usdc.approve(address(vault), type(uint256).max);
        }

        // One default program, so most tests can start straight away.
        vm.startPrank(owner);
        vault.setTokenAllowed(address(usdc), true);
        programId = vault.createProgram(_defaultParams());
        vm.stopPrank();
    }

    // ---- program helpers ----

    /// @dev A valid parameter set. Tests tweak ONE field to check one rule.
    ///      Enrollment ends in 7 days, saving starts in 14 days, 12 x 30-day installments.
    function _defaultParams() internal view returns (ISavingsVault.CreateProgramParams memory) {
        return ISavingsVault.CreateProgramParams({
            token: IERC20(address(usdc)),
            name: "12-month Home Deposit",
            enrollmentEnd: uint64(block.timestamp + 7 days),
            startTime: uint64(block.timestamp + 14 days),
            installmentCount: 12,
            installmentInterval: 30 days,
            graceSeconds: 3 days,
            earlyExitFeeBps: 500, // 5%
            minTarget: 100 * USDC,
            maxTarget: 10_000 * USDC
        });
    }

    // ---- plan helpers ----

    function _openPlan(address user, uint256 target) internal returns (uint256 planId) {
        vm.prank(user);
        planId = vault.openPlan(programId, target, 0);
    }

    function _deposit(address user, uint256 planId, uint256 amount) internal {
        vm.prank(user);
        vault.deposit(planId, amount);
    }

    /// @dev Opens a plan and deposits the full target, so it is "funded".
    function _openAndFund(address user, uint256 target) internal returns (uint256 planId) {
        planId = _openPlan(user, target);
        _deposit(user, planId, target);
    }

    function _exit(address user, uint256 planId) internal {
        vm.prank(user);
        vault.exitEarly(planId);
    }

    function _withdraw(address user, uint256 planId) internal {
        vm.prank(user);
        vault.withdraw(planId);
    }

    function _maturity() internal view returns (uint256) {
        return vault.getProgram(programId).maturityTime;
    }

    function _startTime() internal view returns (uint256) {
        return vault.getProgram(programId).startTime;
    }

    /// @dev A fresh funded and approved user (for tests that need more than three people).
    function _newUser(string memory name) internal returns (address u) {
        u = makeAddr(name);
        usdc.mint(u, INITIAL_BALANCE);
        vm.prank(u);
        usdc.approve(address(vault), type(uint256).max);
    }

    // ---- time helpers ----

    /// @dev Move the clock forward by `secondsToAdd`.
    function _skip(uint256 secondsToAdd) internal {
        vm.warp(block.timestamp + secondsToAdd);
    }

    /// @dev Jump the clock to an exact timestamp.
    function _warpTo(uint256 timestamp) internal {
        vm.warp(timestamp);
    }
}
