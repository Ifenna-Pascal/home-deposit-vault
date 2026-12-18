// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SavingsVaultBase} from "./SavingsVault.Base.t.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";

contract SavingsVaultGroupsTest is SavingsVaultBase {
    uint256 internal constant TARGET = 1_200 * USDC;

    address internal dave;
    address internal erin;
    address internal frank;

    function setUp() public override {
        super.setUp();
        dave = _newUser("dave");
        erin = _newUser("erin");
        frank = _newUser("frank");
    }

    function _createGroup(address who) internal returns (uint256 groupId) {
        vm.prank(who);
        groupId = vault.createGroup("Home Savers");
    }

    function _join(uint256 groupId, address inviter, address user) internal {
        vm.prank(inviter);
        vault.inviteToGroup(groupId, user);
        vm.prank(user);
        vault.acceptInvite(groupId);
    }

    /// @dev Fills a group to 5 members: alice, bob, carol, dave, erin.
    function _fullGroup() internal returns (uint256 groupId) {
        groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        _join(groupId, alice, carol);
        _join(groupId, alice, dave);
        _join(groupId, alice, erin);
    }

    /*//////////////////////////////////////////////////////////////
                               createGroup
    //////////////////////////////////////////////////////////////*/

    function test_createGroup_creatorBecomesFirstMember() public {
        uint256 groupId = _createGroup(alice);
        assertEq(groupId, 1);
        assertEq(vault.nextGroupId(), 2);
        assertTrue(vault.isGroupMember(groupId, alice));

        ISavingsVault.Group memory g = vault.getGroup(groupId);
        assertEq(g.creator, alice);
        assertEq(g.name, "Home Savers");
        assertEq(g.memberCount, 1);
        assertEq(g.planIds.length, 0);
    }

    function test_createGroup_emitsEvents() public {
        vm.expectEmit(true, true, false, true, address(vault));
        emit ISavingsVault.GroupCreated(1, alice, "Home Savers");
        vm.expectEmit(true, true, false, true, address(vault));
        emit ISavingsVault.MemberJoined(1, alice);
        _createGroup(alice);
    }

    function test_createGroup_emptyNameReverts() public {
        vm.expectRevert(ISavingsVault.EmptyName.selector);
        vm.prank(alice);
        vault.createGroup("");
    }

    /*//////////////////////////////////////////////////////////////
                            invite / accept
    //////////////////////////////////////////////////////////////*/

    function test_invite_thenAcceptJoinsGroup() public {
        uint256 groupId = _createGroup(alice);

        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.MemberInvited(groupId, bob, alice);
        vm.prank(alice);
        vault.inviteToGroup(groupId, bob);
        assertTrue(vault.isInvited(groupId, bob));
        assertFalse(vault.isGroupMember(groupId, bob));

        vm.prank(bob);
        vault.acceptInvite(groupId);
        assertTrue(vault.isGroupMember(groupId, bob));
        assertFalse(vault.isInvited(groupId, bob)); // invite consumed
        assertEq(vault.getGroup(groupId).memberCount, 2);
    }

    function test_invite_nonMemberCannotInvite() public {
        uint256 groupId = _createGroup(alice);
        vm.expectRevert(ISavingsVault.NotGroupMember.selector);
        vm.prank(bob);
        vault.inviteToGroup(groupId, carol);
    }

    function test_invite_existingMemberReverts() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        vm.expectRevert(ISavingsVault.AlreadyMember.selector);
        vm.prank(alice);
        vault.inviteToGroup(groupId, bob);
    }

    function test_invite_zeroAddressReverts() public {
        uint256 groupId = _createGroup(alice);
        vm.expectRevert(ISavingsVault.ZeroAddress.selector);
        vm.prank(alice);
        vault.inviteToGroup(groupId, address(0));
    }

    function test_invite_unknownGroupReverts() public {
        vm.expectRevert(ISavingsVault.GroupNotFound.selector);
        vm.prank(alice);
        vault.inviteToGroup(7, bob);
    }

    function test_invite_fullGroupReverts() public {
        uint256 groupId = _fullGroup();
        assertEq(vault.getGroup(groupId).memberCount, 5);
        vm.expectRevert(ISavingsVault.GroupFull.selector);
        vm.prank(alice);
        vault.inviteToGroup(groupId, frank);
    }

    function test_accept_notInvitedReverts() public {
        uint256 groupId = _createGroup(alice);
        vm.expectRevert(ISavingsVault.NotInvited.selector);
        vm.prank(bob);
        vault.acceptInvite(groupId);
    }

    function test_accept_cannotAcceptTwice() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        vm.expectRevert(ISavingsVault.NotInvited.selector);
        vm.prank(bob);
        vault.acceptInvite(groupId);
    }

    function test_accept_unknownGroupReverts() public {
        vm.expectRevert(ISavingsVault.GroupNotFound.selector);
        vm.prank(bob);
        vault.acceptInvite(3);
    }

    function test_accept_lastSeatGoesToFirstToAccept() public {
        uint256 groupId = _createGroup(alice);
        // Five invites are allowed while the group is not yet full.
        address[5] memory invitees = [bob, carol, dave, erin, frank];
        for (uint256 i = 0; i < 5; i++) {
            vm.prank(alice);
            vault.inviteToGroup(groupId, invitees[i]);
        }
        for (uint256 i = 0; i < 4; i++) {
            vm.prank(invitees[i]);
            vault.acceptInvite(groupId);
        }
        assertEq(vault.getGroup(groupId).memberCount, 5);

        vm.expectRevert(ISavingsVault.GroupFull.selector);
        vm.prank(frank);
        vault.acceptInvite(groupId);
    }

    /*//////////////////////////////////////////////////////////////
                               leaveGroup
    //////////////////////////////////////////////////////////////*/

    function test_leave_memberWithoutPlanCanLeave() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);

        vm.expectEmit(true, true, false, true, address(vault));
        emit ISavingsVault.MemberLeft(groupId, bob);
        vm.prank(bob);
        vault.leaveGroup(groupId);

        assertFalse(vault.isGroupMember(groupId, bob));
        assertEq(vault.getGroup(groupId).memberCount, 1);
    }

    function test_leave_blockedWhileHavingAnActivePlanInGroup() public {
        uint256 groupId = _createGroup(alice);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, groupId);

        vm.expectRevert(ISavingsVault.ActivePlanInGroup.selector);
        vm.prank(alice);
        vault.leaveGroup(groupId);
    }

    function test_leave_allowedAfterExitingThePlan() public {
        uint256 groupId = _createGroup(alice);
        vm.prank(alice);
        uint256 planId = vault.openPlan(programId, TARGET, groupId);
        _exit(alice, planId);

        vm.prank(alice);
        vault.leaveGroup(groupId);
        assertFalse(vault.isGroupMember(groupId, alice));
    }

    function test_leave_allowedAfterWithdrawing() public {
        uint256 groupId = _createGroup(alice);
        vm.prank(alice);
        uint256 planId = vault.openPlan(programId, TARGET, groupId);
        _warpTo(_maturity());
        _withdraw(alice, planId);

        vm.prank(alice);
        vault.leaveGroup(groupId);
    }

    function test_leave_otherMembersPlanDoesNotBlockMe() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        vm.prank(alice);
        vault.openPlan(programId, TARGET, groupId);

        vm.prank(bob);
        vault.leaveGroup(groupId);
    }

    function test_leave_nonMemberReverts() public {
        uint256 groupId = _createGroup(alice);
        vm.expectRevert(ISavingsVault.NotGroupMember.selector);
        vm.prank(bob);
        vault.leaveGroup(groupId);
    }

    function test_leave_freesASeatAndAllowsReinvite() public {
        uint256 groupId = _fullGroup();
        vm.prank(erin);
        vault.leaveGroup(groupId);
        _join(groupId, alice, frank);
        assertEq(vault.getGroup(groupId).memberCount, 5);
        assertFalse(vault.isGroupMember(groupId, erin));
    }

    /*//////////////////////////////////////////////////////////////
                        plans linked to a group
    //////////////////////////////////////////////////////////////*/

    function test_openPlan_withGroupLinksThePlan() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);

        vm.prank(alice);
        uint256 alicePlan = vault.openPlan(programId, TARGET, groupId);
        vm.prank(bob);
        uint256 bobPlan = vault.openPlan(programId, TARGET, groupId);

        assertEq(vault.getPlan(alicePlan).groupId, groupId);
        ISavingsVault.Group memory g = vault.getGroup(groupId);
        assertEq(g.planIds.length, 2);
        assertEq(g.planIds[0], alicePlan);
        assertEq(g.planIds[1], bobPlan);
    }

    function test_openPlan_nonMemberCannotUseGroup() public {
        uint256 groupId = _createGroup(alice);
        vm.expectRevert(ISavingsVault.NotGroupMember.selector);
        vm.prank(bob);
        vault.openPlan(programId, TARGET, groupId);
    }

    function test_openPlan_groupPlanListIsCapped() public {
        uint256 groupId = _createGroup(alice);
        // Alice joins five different programs, all linked to the same group.
        vm.prank(alice);
        vault.openPlan(programId, TARGET, groupId);
        for (uint256 i = 1; i < 5; i++) {
            vm.prank(owner);
            uint256 pid = vault.createProgram(_defaultParams());
            vm.prank(alice);
            vault.openPlan(pid, TARGET, groupId);
        }
        assertEq(vault.getGroup(groupId).planIds.length, 5);

        vm.prank(owner);
        uint256 pid6 = vault.createProgram(_defaultParams());
        vm.expectRevert(ISavingsVault.GroupFull.selector);
        vm.prank(alice);
        vault.openPlan(pid6, TARGET, groupId);
    }

    function test_groupMembersMoneyStaysSeparate() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        vm.prank(alice);
        uint256 alicePlan = vault.openPlan(programId, TARGET, groupId);
        vm.prank(bob);
        uint256 bobPlan = vault.openPlan(programId, TARGET, groupId);
        _deposit(alice, alicePlan, 500 * USDC);

        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        vm.prank(bob);
        vault.deposit(alicePlan, 1 * USDC);
        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        vm.prank(bob);
        vault.exitEarly(alicePlan);

        assertEq(vault.getPlan(bobPlan).deposited, 0);
    }

    function test_groupsStillWorkWhileDepositsArePaused() public {
        vm.prank(owner);
        vault.pauseDeposits();
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);
        vm.prank(bob);
        vault.leaveGroup(groupId);
    }

    /*//////////////////////////////////////////////////////////////
                             getGroupProgress
    //////////////////////////////////////////////////////////////*/

    function test_groupProgress_totalsAndStatuses() public {
        uint256 groupId = _createGroup(alice);
        _join(groupId, alice, bob);

        vm.prank(alice);
        uint256 alicePlan = vault.openPlan(programId, TARGET, groupId);
        vm.prank(bob);
        uint256 bobPlan = vault.openPlan(programId, TARGET, groupId);
        _deposit(alice, alicePlan, 300 * USDC);
        _deposit(bob, bobPlan, TARGET);

        _warpTo(_startTime()); // alice has not fallen behind yet (still in grace)

        (
            uint256 totalTarget,
            uint256 totalDeposited,
            uint256[] memory planIds,
            address[] memory planOwners,
            ISavingsVault.PlanStatus[] memory statuses
        ) = vault.getGroupProgress(groupId);

        assertEq(totalTarget, 2 * TARGET);
        assertEq(totalDeposited, 300 * USDC + TARGET);
        assertEq(planIds.length, 2);
        assertEq(planIds[0], alicePlan);
        assertEq(planOwners[0], alice);
        assertEq(planOwners[1], bob);
        assertEq(uint8(statuses[0]), uint8(ISavingsVault.PlanStatus.OnTrack));
        assertEq(uint8(statuses[1]), uint8(ISavingsVault.PlanStatus.Funded));
    }

    function test_groupProgress_emptyGroup() public {
        uint256 groupId = _createGroup(alice);
        (uint256 t, uint256 d, uint256[] memory ids,,) = vault.getGroupProgress(groupId);
        assertEq(t, 0);
        assertEq(d, 0);
        assertEq(ids.length, 0);
    }

    function test_groupProgress_unknownGroupReverts() public {
        vm.expectRevert(ISavingsVault.GroupNotFound.selector);
        vault.getGroupProgress(1);
    }
}
