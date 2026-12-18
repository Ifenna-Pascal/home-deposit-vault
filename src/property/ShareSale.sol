// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IComplianceRegistry} from "../interfaces/IComplianceRegistry.sol";
import {IPropertyShares} from "../interfaces/IPropertyShares.sol";
import {IShareSale} from "../interfaces/IShareSale.sol";

/// @title ShareSale
/// @notice One contract, many offerings. It NEVER holds payment tokens: every payment goes
///         straight from the buyer to the issuer's treasury.
contract ShareSale is IShareSale, Ownable2Step, ReentrancyGuard {
    using SafeERC20 for IERC20;

    enum OfferingState {
        Open,
        Closed
    }

    struct Offering {
        IERC20 shares;
        IERC20 paymentToken;
        uint256 pricePerShare; // payment-token units per whole share
        address treasury;
        uint256 sharesRemaining;
        uint64 startTime;
        uint64 endTime;
        uint256 minPurchase; // in shares
        uint256 maxPerWallet; // in shares; 0 = no cap
        OfferingState state;
        address issuer; // may close the offering
    }

    /// @dev Inputs for a new offering (the factory fills this in).
    struct NewOffering {
        IERC20 shares;
        IERC20 paymentToken;
        uint256 pricePerShare;
        address treasury;
        uint64 startTime;
        uint64 endTime;
        uint256 minPurchase;
        uint256 maxPerWallet;
        address issuer;
    }

    IComplianceRegistry public immutable override registry;

    address public factory;
    mapping(uint256 propertyId => Offering) public offerings;
    mapping(uint256 propertyId => mapping(address buyer => uint256)) public purchased;
    mapping(address vault => bool) public approvedVault;

    event FactorySet(address indexed factory);
    event VaultApprovalSet(address indexed vault, bool allowed);
    event OfferingCreated(
        uint256 indexed propertyId,
        address indexed shares,
        address paymentToken,
        uint256 pricePerShare,
        address treasury,
        uint256 sharesForSale,
        uint64 startTime,
        uint64 endTime,
        address issuer
    );
    event Purchased(
        uint256 indexed propertyId, address indexed payer, address indexed beneficiary, uint256 shares, uint256 cost
    );
    event OfferingClosedEvent(uint256 indexed propertyId, address indexed closedBy);

    error NotFactory();
    error NotApprovedVault();
    error NotIssuerOrNotEnded();
    error OfferingNotFound();
    error OfferingAlreadyExists();
    error OfferingNotOpen();
    error InvalidOffering();
    error OutsideSaleWindow();
    error ZeroShares();
    error BelowMinPurchase();
    error ExceedsRemaining();
    error ExceedsWalletCap();
    error BuyerNotApproved();
    error SlippageExceeded();
    error CostOverflow();
    error ZeroAddress();

    modifier onlyFactory() {
        if (msg.sender != factory) revert NotFactory();
        _;
    }

    constructor(address initialOwner, IComplianceRegistry registry_) Ownable(initialOwner) {
        if (address(registry_) == address(0)) revert ZeroAddress();
        registry = registry_;
    }

    /*//////////////////////////////////////////////////////////////
                                 ADMIN
    //////////////////////////////////////////////////////////////*/

    function setFactory(address newFactory) external onlyOwner {
        if (newFactory == address(0)) revert ZeroAddress();
        factory = newFactory;
        emit FactorySet(newFactory);
    }

    /// @notice Vaults allowed to call purchaseFor. Keep this list tiny and reviewed.
    function setApprovedVault(address vault, bool allowed) external onlyOwner {
        if (vault == address(0)) revert ZeroAddress();
        approvedVault[vault] = allowed;
        emit VaultApprovalSet(vault, allowed);
    }

    /*//////////////////////////////////////////////////////////////
                              OFFERING SETUP
    //////////////////////////////////////////////////////////////*/

    function createOffering(uint256 propertyId, NewOffering calldata o) external onlyFactory {
        if (address(offerings[propertyId].shares) != address(0)) revert OfferingAlreadyExists();
        if (
            address(o.shares) == address(0) || address(o.paymentToken) == address(0) || o.pricePerShare == 0
                || o.treasury == address(0) || o.issuer == address(0) || o.minPurchase == 0 || o.endTime <= o.startTime
                || o.endTime <= block.timestamp || (o.maxPerWallet != 0 && o.maxPerWallet < o.minPurchase)
        ) revert InvalidOffering();

        // The share contract must already hold the shares we are about to sell.
        uint256 forSale = o.shares.balanceOf(address(this));
        if (forSale == 0) revert InvalidOffering();

        Offering storage off = offerings[propertyId];
        off.shares = o.shares;
        off.paymentToken = o.paymentToken;
        off.pricePerShare = o.pricePerShare;
        off.treasury = o.treasury;
        off.sharesRemaining = forSale;
        off.startTime = o.startTime;
        off.endTime = o.endTime;
        off.minPurchase = o.minPurchase;
        off.maxPerWallet = o.maxPerWallet;
        off.state = OfferingState.Open;
        off.issuer = o.issuer;

        emit OfferingCreated(
            propertyId,
            address(o.shares),
            address(o.paymentToken),
            o.pricePerShare,
            o.treasury,
            forSale,
            o.startTime,
            o.endTime,
            o.issuer
        );
    }

    /// @notice Closes the offering and burns unsold shares (which unlocks rent deposits).
    ///         The issuer may close any time; anyone may close once the sale window has ended.
    function closeOffering(uint256 propertyId) external nonReentrant {
        Offering storage off = _getOffering(propertyId);
        if (off.state != OfferingState.Open) revert OfferingNotOpen();
        if (msg.sender != off.issuer && block.timestamp <= off.endTime) revert NotIssuerOrNotEnded();

        off.state = OfferingState.Closed;
        off.sharesRemaining = 0;
        emit OfferingClosedEvent(propertyId, msg.sender);

        IPropertyShares(address(off.shares)).closeOffering();
    }

    /*//////////////////////////////////////////////////////////////
                                  BUYING
    //////////////////////////////////////////////////////////////*/

    /// @notice An approved buyer pays and receives shares directly.
    function buy(uint256 propertyId, uint256 shares, uint256 maxPayment) external nonReentrant returns (uint256 cost) {
        cost = _buy(propertyId, msg.sender, msg.sender, shares, maxPayment);
    }

    /// @inheritdoc IShareSale
    function purchaseFor(uint256 propertyId, address beneficiary, uint256 shares, uint256 maxPayment)
        external
        override
        nonReentrant
        returns (uint256 cost)
    {
        if (!approvedVault[msg.sender]) revert NotApprovedVault();
        if (beneficiary == address(0)) revert ZeroAddress();
        cost = _buy(propertyId, msg.sender, beneficiary, shares, maxPayment);
    }

    /// @inheritdoc IShareSale
    function quote(uint256 propertyId, uint256 shares) public view override returns (uint256) {
        Offering storage off = _getOffering(propertyId);
        return _cost(off.pricePerShare, shares);
    }

    function _buy(uint256 propertyId, address payer, address beneficiary, uint256 shares, uint256 maxPayment)
        internal
        returns (uint256 cost)
    {
        Offering storage off = _getOffering(propertyId);
        if (off.state != OfferingState.Open) revert OfferingNotOpen();
        if (block.timestamp < off.startTime || block.timestamp > off.endTime) revert OutsideSaleWindow();
        if (shares == 0) revert ZeroShares();
        if (shares < off.minPurchase) revert BelowMinPurchase();
        if (shares > off.sharesRemaining) revert ExceedsRemaining();

        uint256 newTotal = purchased[propertyId][beneficiary] + shares;
        if (off.maxPerWallet != 0 && newTotal > off.maxPerWallet) revert ExceedsWalletCap();
        if (!registry.isApproved(beneficiary)) revert BuyerNotApproved();

        cost = _cost(off.pricePerShare, shares);
        if (cost > maxPayment) revert SlippageExceeded(); // slippage guard

        // Effects first
        off.sharesRemaining -= shares;
        purchased[propertyId][beneficiary] = newTotal;
        emit Purchased(propertyId, payer, beneficiary, shares, cost);

        // Interactions: money goes straight to the treasury; this contract never holds it.
        off.paymentToken.safeTransferFrom(payer, off.treasury, cost);
        off.shares.safeTransfer(beneficiary, shares);
    }

    function _cost(uint256 price, uint256 shares) internal pure returns (uint256) {
        if (shares != 0 && price > type(uint256).max / shares) revert CostOverflow();
        return shares * price;
    }

    function _getOffering(uint256 propertyId) internal view returns (Offering storage off) {
        off = offerings[propertyId];
        if (address(off.shares) == address(0)) revert OfferingNotFound();
    }
}
