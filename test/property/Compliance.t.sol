// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ComplianceRegistry} from "../../src/compliance/ComplianceRegistry.sol";

contract ComplianceRegistryTest is Test {
    ComplianceRegistry internal registry;

    address internal owner = makeAddr("owner");
    address internal verifier = makeAddr("verifier");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");

    function setUp() public {
        vm.warp(1_000);
        registry = new ComplianceRegistry(owner);
        vm.prank(owner);
        registry.setVerifier(verifier);
    }

    function _notOwner(address who) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, who);
    }

    /*//////////////////////////// roles ////////////////////////////*/

    function test_setVerifier_onlyOwner() public {
        vm.expectRevert(_notOwner(alice));
        vm.prank(alice);
        registry.setVerifier(alice);
    }

    function test_setVerifier_rejectsZero() public {
        vm.expectRevert(ComplianceRegistry.ZeroAddress.selector);
        vm.prank(owner);
        registry.setVerifier(address(0));
    }

    function test_setVerifier_emitsAndStores() public {
        vm.expectEmit(true, false, false, false, address(registry));
        emit ComplianceRegistry.VerifierSet(bob);
        vm.prank(owner);
        registry.setVerifier(bob);
        assertEq(registry.verifier(), bob);
    }

    function test_ownerCannotApproveOnlyVerifierCan() public {
        vm.expectRevert(ComplianceRegistry.NotVerifier.selector);
        vm.prank(owner);
        registry.setApproved(alice, 5_000);
    }

    function test_strangerCannotApprove() public {
        vm.expectRevert(ComplianceRegistry.NotVerifier.selector);
        vm.prank(alice);
        registry.setApproved(alice, 5_000);
    }

    function test_ownershipIsTwoStep() public {
        vm.prank(owner);
        registry.transferOwnership(alice);
        assertEq(registry.owner(), owner);
        vm.prank(alice);
        registry.acceptOwnership();
        assertEq(registry.owner(), alice);
    }

    /*//////////////////////////// approval ////////////////////////////*/

    function test_approve_setsAndEmits() public {
        vm.expectEmit(true, false, false, true, address(registry));
        emit ComplianceRegistry.ApprovalSet(alice, 5_000);
        vm.prank(verifier);
        registry.setApproved(alice, 5_000);
        assertTrue(registry.isApproved(alice));
        assertEq(registry.approvedUntil(alice), 5_000);
    }

    function test_neverApprovedIsNotApproved() public view {
        assertFalse(registry.isApproved(alice));
    }

    function test_expiryBoundary() public {
        vm.prank(verifier);
        registry.setApproved(alice, 2_000);

        vm.warp(1_999);
        assertTrue(registry.isApproved(alice)); // one second before expiry
        vm.warp(2_000);
        assertFalse(registry.isApproved(alice)); // approvedUntil must be strictly > now
        vm.warp(2_001);
        assertFalse(registry.isApproved(alice));
    }

    function test_expiryInThePastOrNowReverts() public {
        vm.startPrank(verifier);
        vm.expectRevert(ComplianceRegistry.InvalidExpiry.selector);
        registry.setApproved(alice, 999);
        vm.expectRevert(ComplianceRegistry.InvalidExpiry.selector);
        registry.setApproved(alice, 1_000); // == now
        vm.stopPrank();
    }

    function test_zeroRemovesApproval() public {
        vm.startPrank(verifier);
        registry.setApproved(alice, 5_000);
        registry.setApproved(alice, 0);
        vm.stopPrank();
        assertFalse(registry.isApproved(alice));
    }

    function test_zeroAddressCannotBeApproved() public {
        vm.expectRevert(ComplianceRegistry.ZeroAddress.selector);
        vm.prank(verifier);
        registry.setApproved(address(0), 5_000);
    }

    /*//////////////////////////// freezing ////////////////////////////*/

    function test_frozenUserIsNotApprovedEvenBeforeExpiry() public {
        vm.startPrank(verifier);
        registry.setApproved(alice, 5_000);
        registry.setFrozen(alice, true);
        vm.stopPrank();
        assertFalse(registry.isApproved(alice));
        assertTrue(registry.isFrozen(alice));
    }

    function test_unfreezeRestoresApproval() public {
        vm.startPrank(verifier);
        registry.setApproved(alice, 5_000);
        registry.setFrozen(alice, true);
        registry.setFrozen(alice, false);
        vm.stopPrank();
        assertTrue(registry.isApproved(alice));
    }

    function test_freezeOnlyVerifier() public {
        vm.expectRevert(ComplianceRegistry.NotVerifier.selector);
        vm.prank(owner);
        registry.setFrozen(alice, true);
    }

    function test_freezeEmitsAndRejectsZero() public {
        vm.expectEmit(true, false, false, true, address(registry));
        emit ComplianceRegistry.FrozenSet(alice, true);
        vm.prank(verifier);
        registry.setFrozen(alice, true);

        vm.expectRevert(ComplianceRegistry.ZeroAddress.selector);
        vm.prank(verifier);
        registry.setFrozen(address(0), true);
    }

    /*//////////////////////////// batch ////////////////////////////*/

    function test_batchApprovesEveryone() public {
        address[] memory users = new address[](3);
        users[0] = alice;
        users[1] = bob;
        users[2] = makeAddr("carol");
        vm.prank(verifier);
        registry.setApprovedBatch(users, 9_000);
        for (uint256 i = 0; i < 3; i++) {
            assertTrue(registry.isApproved(users[i]));
        }
    }

    function test_batchMaxSizeAllowedAndOneMoreReverts() public {
        address[] memory ok = new address[](100);
        for (uint256 i = 0; i < 100; i++) {
            ok[i] = address(uint160(0x1000 + i));
        }
        vm.prank(verifier);
        registry.setApprovedBatch(ok, 9_000);

        address[] memory tooMany = new address[](101);
        vm.expectRevert(ComplianceRegistry.BatchTooLarge.selector);
        vm.prank(verifier);
        registry.setApprovedBatch(tooMany, 9_000);
    }

    function test_batchOnlyVerifier() public {
        address[] memory users = new address[](1);
        users[0] = alice;
        vm.expectRevert(ComplianceRegistry.NotVerifier.selector);
        vm.prank(alice);
        registry.setApprovedBatch(users, 9_000);
    }

    function test_batchWithZeroAddressRevertsWholeBatch() public {
        address[] memory users = new address[](2);
        users[0] = alice;
        users[1] = address(0);
        vm.expectRevert(ComplianceRegistry.ZeroAddress.selector);
        vm.prank(verifier);
        registry.setApprovedBatch(users, 9_000);
        assertFalse(registry.isApproved(alice)); // atomic: nobody got approved
    }
}
