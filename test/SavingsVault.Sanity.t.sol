// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";

contract SavingsVaultSanityTest is SavingsVaultBase {
    function test_usdcHasSixDecimals() public view {
        assertEq(usdc.decimals(), 6);
    }

    function test_usersWereFunded() public view {
        assertEq(usdc.balanceOf(alice), INITIAL_BALANCE);
        assertEq(usdc.balanceOf(bob), INITIAL_BALANCE);
        assertEq(usdc.balanceOf(carol), INITIAL_BALANCE);
    }

    function test_usersApprovedVault() public view {
        assertEq(usdc.allowance(alice, address(vault)), type(uint256).max);
        assertEq(usdc.allowance(bob, address(vault)), type(uint256).max);
        assertEq(usdc.allowance(carol, address(vault)), type(uint256).max);
    }

    function test_vaultOwnerIsSet() public view {
        assertEq(vault.owner(), owner);
    }

    function test_timeHelpers() public {
        uint256 start = block.timestamp;
        _skip(1 days);
        assertEq(block.timestamp, start + 1 days);
        _warpTo(start + 30 days);
        assertEq(block.timestamp, start + 30 days);
    }

    function test_ownershipIsTwoStep() public {
        vm.prank(owner);
        vault.transferOwnership(alice);
        assertEq(vault.owner(), owner); // not moved yet
        assertEq(vault.pendingOwner(), alice);

        vm.prank(alice);
        vault.acceptOwnership();
        assertEq(vault.owner(), alice);
    }
}
