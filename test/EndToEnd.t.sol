// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PropertyBase} from "./property/PropertyBase.t.sol";
import {PropertyShares} from "../src/property/PropertyShares.sol";
import {SavingsVault} from "../src/SavingsVault.sol";
import {ISavingsVault} from "../src/interfaces/ISavingsVault.sol";
import {IComplianceRegistry} from "../src/interfaces/IComplianceRegistry.sol";
import {PropertyFactory} from "../src/property/PropertyFactory.sol";
import {MaliciousSale} from "./mocks/MaliciousSale.sol";

/// @notice Stage 3: savings vault connected to property shares. All mocks, no fork.
contract EndToEndTest is PropertyBase {
    SavingsVault internal vault;
    uint256 internal programId;
    uint256 internal tokenId;
    PropertyShares internal shares;

    uint256 internal constant TARGET = 1_200 * USDC;

    function setUp() public override {
        super.setUp();

        // Vault + a short program (1 installment of 30 days) so maturity is reachable.
        vm.startPrank(admin);
        vault = new SavingsVault(admin);
        vault.setTokenAllowed(address(usdc), true);
        programId = vault.createProgram(
            ISavingsVault.CreateProgramParams({
                token: IERC20(address(usdc)),
                name: "Short program",
                enrollmentEnd: uint64(block.timestamp + 1 days),
                startTime: uint64(block.timestamp + 1 days),
                installmentCount: 1,
                installmentInterval: 30 days,
                graceSeconds: 1 days,
                earlyExitFeeBps: 1000,
                minTarget: 100 * USDC,
                maxTarget: 10_000 * USDC
            })
        );
        vault.setApprovedSale(address(sale), true);
        sale.setApprovedVault(address(vault), true);
        vm.stopPrank();

        // Property sale stays open long enough to cover maturity.
        PropertyFactory.CreatePropertyParams memory p = _params();
        p.saleEnd = uint64(block.timestamp + 90 days);
        (tokenId, shares) = _createProperty(p);

        address[3] memory savers = [bob, carol, outsider];
        for (uint256 i = 0; i < savers.length; i++) {
            vm.prank(savers[i]);
            usdc.approve(address(vault), type(uint256).max);
        }
    }

    function _saveAndMature(address who, uint256 target) internal returns (uint256 planId) {
        vm.startPrank(who);
        planId = vault.openPlan(programId, target, 0);
        vault.deposit(planId, target);
        vm.stopPrank();
    }

    function _mature() internal {
        vm.warp(vault.getProgram(programId).maturityTime);
    }

    function _buyShares(address who, uint256 planId, uint256 n, uint256 maxCost) internal {
        vm.prank(who);
        vault.buyShares(planId, address(sale), tokenId, n, maxCost);
    }

    /*//////////////////////////////////////////////////////////////
                         full journey end-to-end
    //////////////////////////////////////////////////////////////*/

    function test_e2e_saveMatureBuyEarnRent() public {
        // bob saves; carol saves and quits early (10% fee feeds bob's bonus)
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        uint256 carolPlan = _saveAndMature(carol, TARGET);
        vm.prank(carol);
        vault.exitEarly(carolPlan); // 120 USDC fee into the pool

        _mature();
        vault.finalizeProgram(programId);

        // bob has 1,200 + 120 bonus = 1,320. 13 shares cost 1,300; 20 is refunded.
        uint256 before = usdc.balanceOf(bob);
        vm.expectEmit(true, true, true, true, address(vault));
        emit ISavingsVault.SharesBought(bobPlan, address(sale), tokenId, 13, 1_300 * USDC, 20 * USDC);
        _buyShares(bob, bobPlan, 13, 1_320 * USDC);

        assertEq(shares.balanceOf(bob), 13);
        assertEq(usdc.balanceOf(bob) - before, 20 * USDC);
        assertEq(usdc.balanceOf(treasury), 1_300 * USDC);
        assertEq(usdc.allowance(address(vault), address(sale)), 0); // approval reset
        assertEq(uint8(vault.getPlan(bobPlan).state), uint8(ISavingsVault.PlanState.Closed));

        // close offering, rent flows, bob is the only holder
        _close(tokenId);
        _depositRent(shares, 650 * USDC, 0);
        assertEq(_claim(bob, shares), 650 * USDC);
    }

    function test_e2e_vaultStillSolventAfterBuy() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        uint256 carolPlan = _saveAndMature(carol, 2_000 * USDC); // stays, withdraws later
        _mature();
        _buyShares(bob, bobPlan, 12, TARGET);

        assertEq(usdc.balanceOf(address(vault)), 2_000 * USDC); // carol's money untouched
        vm.prank(carol);
        vault.withdraw(carolPlan);
        assertEq(usdc.balanceOf(address(vault)), 0);
    }

    function test_leftoverExactlyZero() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        uint256 before = usdc.balanceOf(bob);
        _buyShares(bob, bobPlan, 12, TARGET); // 12 * 100 = 1,200 exactly
        assertEq(usdc.balanceOf(bob), before);
        assertEq(shares.balanceOf(bob), 12);
    }

    /*//////////////////////////////////////////////////////////////
                               edge cases
    //////////////////////////////////////////////////////////////*/

    function test_beforeMaturityReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        vm.expectRevert(ISavingsVault.NotMatured.selector);
        _buyShares(bob, bobPlan, 1, PRICE);
    }

    function test_buyThenWithdrawReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        _buyShares(bob, bobPlan, 1, TARGET);
        vm.expectRevert(ISavingsVault.PlanNotActive.selector);
        vm.prank(bob);
        vault.withdraw(bobPlan);
    }

    function test_zeroSharesReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.ZeroShares.selector);
        _buyShares(bob, bobPlan, 0, TARGET);
    }

    function test_priceAboveMaxCostRevertsAndWithdrawStillWorks() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(); // ShareSale.SlippageExceeded bubbles up
        _buyShares(bob, bobPlan, 12, 1_199 * USDC);

        vm.prank(bob);
        vault.withdraw(bobPlan); // nothing was lost
        assertEq(usdc.balanceOf(bob), 1_000_000 * USDC);
    }

    function test_maxCostAboveAvailableReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.MaxCostExceedsAvailable.selector);
        _buyShares(bob, bobPlan, 12, TARGET + 1);
    }

    function test_soldOutOfferingReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _buy(carol, tokenId, TOTAL_SHARES); // carol buys everything directly
        _mature();
        vm.expectRevert(); // ExceedsRemaining from ShareSale
        _buyShares(bob, bobPlan, 1, TARGET);
        assertEq(uint8(vault.getPlan(bobPlan).state), uint8(ISavingsVault.PlanState.Active)); // rolled back
    }

    function test_unapprovedUserReverts() public {
        uint256 planId = _saveAndMature(outsider, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.BuyerNotApproved.selector);
        vm.prank(outsider);
        vault.buyShares(planId, address(sale), tokenId, 1, TARGET);
    }

    function test_unapprovedSaleReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.SaleNotApproved.selector);
        vm.prank(bob);
        vault.buyShares(bobPlan, makeAddr("randomSale"), tokenId, 1, TARGET);
    }

    function test_notPlanOwnerReverts() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.NotPlanOwner.selector);
        _buyShares(carol, bobPlan, 1, TARGET);
    }

    function test_maliciousSaleTakingMoreThanCostReverts() public {
        vm.prank(admin);
        MaliciousSale evil = new MaliciousSale(IComplianceRegistry(address(registry)), IERC20(address(usdc)));
        vm.prank(admin);
        vault.setApprovedSale(address(evil), true);

        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vm.expectRevert(ISavingsVault.SaleMisbehaved.selector);
        vm.prank(bob);
        vault.buyShares(bobPlan, address(evil), tokenId, 1, TARGET);

        // Everything rolled back: bob can still withdraw his full savings.
        assertEq(usdc.balanceOf(admin), 0);
        vm.prank(bob);
        vault.withdraw(bobPlan);
        assertEq(usdc.balanceOf(bob), 1_000_000 * USDC);
    }

    function test_setApprovedSale_onlyOwnerAndNoZero() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, bob));
        vm.prank(bob);
        vault.setApprovedSale(bob, true);
        vm.expectRevert(ISavingsVault.ZeroAddress.selector);
        vm.prank(admin);
        vault.setApprovedSale(address(0), true);
    }

    function test_buySharesFinalizesProgramIfNeeded() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        assertFalse(vault.getProgram(programId).finalized);
        _buyShares(bob, bobPlan, 1, TARGET);
        assertTrue(vault.getProgram(programId).finalized);
    }

    function test_gas_buyShares() public {
        uint256 bobPlan = _saveAndMature(bob, TARGET);
        _mature();
        vault.finalizeProgram(programId);
        uint256 g = gasleft();
        _buyShares(bob, bobPlan, 12, TARGET);
        emit log_named_uint("buyShares gas", g - gasleft());
    }
}
