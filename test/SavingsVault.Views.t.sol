// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultViewsTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;

    function _threePlansForAlice() internal returns (uint256[3] memory ids) {
        ids[0] = _openPlan(alice, TARGET);
        for (uint256 i = 1; i < 3; i++) {
            vm.prank(owner);
            uint256 pid = vault.createProgram(_defaultParams());
            vm.prank(alice);
            ids[i] = vault.openPlan(pid, TARGET, 0);
        }
    }

    function test_getUserPlanIds_returnsAllWithBigLimit() public {
        uint256[3] memory ids = _threePlansForAlice();
        uint256[] memory page = vault.getUserPlanIds(alice, 0, 100);
        assertEq(page.length, 3);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(page[i], ids[i]);
        }
    }

    function test_getUserPlanIds_paginates() public {
        uint256[3] memory ids = _threePlansForAlice();

        uint256[] memory p1 = vault.getUserPlanIds(alice, 0, 2);
        assertEq(p1.length, 2);
        assertEq(p1[0], ids[0]);
        assertEq(p1[1], ids[1]);

        uint256[] memory p2 = vault.getUserPlanIds(alice, 2, 2);
        assertEq(p2.length, 1);
        assertEq(p2[0], ids[2]);
    }

    function test_getUserPlanIds_emptyCases() public {
        _threePlansForAlice();
        assertEq(vault.getUserPlanIds(alice, 3, 5).length, 0); // offset == length
        assertEq(vault.getUserPlanIds(alice, 99, 5).length, 0); // offset beyond
        assertEq(vault.getUserPlanIds(alice, 0, 0).length, 0); // zero limit
        assertEq(vault.getUserPlanIds(bob, 0, 5).length, 0); // user with no plans
    }

    function test_getUserPlanIds_hugeLimitDoesNotOverflow() public {
        _threePlansForAlice();
        assertEq(vault.getUserPlanIds(alice, 1, type(uint256).max).length, 2);
    }

    function test_getPlan_unknownReverts() public {
        vm.expectRevert(ISavingsVault.PlanNotFound.selector);
        vault.getPlan(1);
    }

    function test_getGroup_unknownReverts() public {
        vm.expectRevert(ISavingsVault.GroupNotFound.selector);
        vault.getGroup(1);
        vm.expectRevert(ISavingsVault.GroupNotFound.selector);
        vault.getGroup(0);
    }

    function test_constants() public view {
        assertEq(vault.MAX_FEE_BPS(), 1000);
        assertEq(vault.MAX_GROUP_SIZE(), 5);
        assertEq(vault.BPS(), 10_000);
    }
}
