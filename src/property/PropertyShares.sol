// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IComplianceRegistry} from "../interfaces/IComplianceRegistry.sol";
import {IPropertyShares} from "../interfaces/IPropertyShares.sol";

/// @title PropertyShares
/// @notice Whole-number (0 decimals) ownership shares of ONE property, with restricted transfers and rent payouts.
/// @dev Trust assumption: `owner` can pause transfers and use `forceTransfer` (lost wallet / court order).
///      Owner can NEVER block `claimRent`, and can never take rent that has been credited to a holder.
contract PropertyShares is IPropertyShares, ERC20, Ownable2Step, Pausable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 private constant PRECISION = 1e18;

    struct RentDeposit {
        uint64 date;
        uint256 gross;
        uint256 expenses;
        uint256 net;
        bytes32 memoHash;
    }

    IComplianceRegistry public immutable registry;
    IERC20 public immutable paymentToken;
    address public immutable manager;
    /// @dev Storage (not immutable) because it is read while the constructor mints.
    address public saleContract;

    bool public offeringClosed;

    /// @dev Rent per share, scaled by 1e18.
    uint256 public accRentPerShare;
    /// @dev Remainder of the last division, carried into the next deposit so no rent is lost to rounding.
    uint256 public rentRemainder;
    mapping(address holder => uint256) public rentPerShareSeen;
    mapping(address holder => uint256) public pendingRent;

    RentDeposit[] internal _rentHistory;

    /// @dev True only inside forceTransfer.
    bool private _forcing;

    event OfferingClosed(uint256 unsoldBurned);
    event RentDeposited(
        uint256 indexed index, uint256 gross, uint256 expenses, uint256 net, bytes32 memoHash, uint256 accRentPerShare
    );
    event RentClaimed(address indexed holder, uint256 amount);
    event ForceTransferred(address indexed from, address indexed to, uint256 amount, bytes32 reasonHash);

    error NotManager();
    error NotSaleContract();
    error InvalidMint();
    error InvalidBurn();
    error RecipientNotApproved();
    error SenderFrozen();
    error OfferingNotClosed();
    error OfferingAlreadyClosed();
    error ZeroAmount();
    error ExpensesExceedGross();
    error NothingToClaim();
    error ZeroAddress();
    error CannotForceFromSaleContract();

    constructor(
        string memory name_,
        string memory symbol_,
        uint256 totalShares,
        IComplianceRegistry registry_,
        IERC20 paymentToken_,
        address manager_,
        address saleContract_,
        address admin
    ) ERC20(name_, symbol_) Ownable(admin) {
        if (
            address(registry_) == address(0) || address(paymentToken_) == address(0) || manager_ == address(0)
                || saleContract_ == address(0) || totalShares == 0
        ) revert ZeroAddress();

        registry = registry_;
        paymentToken = paymentToken_;
        manager = manager_;
        saleContract = saleContract_;

        // The entire supply is minted to the sale contract. It is never minted again.
        _mint(saleContract_, totalShares);
    }

    /// @dev Whole shares only.
    function decimals() public pure override returns (uint8) {
        return 0;
    }

    /*//////////////////////////////////////////////////////////////
                              OFFERING CLOSE
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc IPropertyShares
    function closeOffering() external override {
        if (msg.sender != saleContract) revert NotSaleContract();
        if (offeringClosed) revert OfferingAlreadyClosed();
        offeringClosed = true;

        uint256 unsold = balanceOf(saleContract);
        if (unsold > 0) _burn(saleContract, unsold);
        emit OfferingClosed(unsold);
    }

    /*//////////////////////////////////////////////////////////////
                                   RENT
    //////////////////////////////////////////////////////////////*/

    /// @notice Manager deposits rent. `expenses` are paid to the manager at once; the net is shared by holders.
    function depositRent(uint256 gross, uint256 expenses, bytes32 memoHash) external nonReentrant {
        if (msg.sender != manager) revert NotManager();
        // Before the offering closes, unsold shares sit in the sale contract and would be credited rent.
        if (!offeringClosed) revert OfferingNotClosed();
        if (gross == 0) revert ZeroAmount();
        if (expenses > gross) revert ExpensesExceedGross();
        uint256 supply = totalSupply();
        if (supply == 0) revert ZeroAmount();

        uint256 net = gross - expenses;

        // Effects: credit holders (carry the rounding remainder forward)
        uint256 numerator = net * PRECISION + rentRemainder;
        accRentPerShare += numerator / supply;
        rentRemainder = numerator % supply;

        _rentHistory.push(RentDeposit(uint64(block.timestamp), gross, expenses, net, memoHash));
        emit RentDeposited(_rentHistory.length - 1, gross, expenses, net, memoHash, accRentPerShare);

        // Interactions
        paymentToken.safeTransferFrom(msg.sender, address(this), gross);
        if (expenses > 0) paymentToken.safeTransfer(manager, expenses);
    }

    /// @notice Holder claims all rent credited to them so far. Can never be paused.
    function claimRent() external nonReentrant returns (uint256 amount) {
        _settleRent(msg.sender);
        amount = pendingRent[msg.sender];
        if (amount == 0) revert NothingToClaim();

        pendingRent[msg.sender] = 0; // zero BEFORE the transfer
        emit RentClaimed(msg.sender, amount);
        paymentToken.safeTransfer(msg.sender, amount);
    }

    /// @notice Settled plus not-yet-settled rent, without writing anything.
    function pendingRentOf(address holder) public view returns (uint256) {
        uint256 delta = accRentPerShare - rentPerShareSeen[holder];
        return pendingRent[holder] + (balanceOf(holder) * delta) / PRECISION;
    }

    function rentHistoryCount() external view returns (uint256) {
        return _rentHistory.length;
    }

    function rentAt(uint256 index) external view returns (RentDeposit memory) {
        return _rentHistory[index];
    }

    /// @dev pending += balance * (acc - seen) / 1e18. MUST run before any balance change of `holder`.
    function _settleRent(address holder) internal {
        uint256 acc = accRentPerShare;
        uint256 seen = rentPerShareSeen[holder];
        if (acc != seen) {
            pendingRent[holder] += (balanceOf(holder) * (acc - seen)) / PRECISION;
            rentPerShareSeen[holder] = acc;
        }
    }

    /*//////////////////////////////////////////////////////////////
                                 ADMIN
    //////////////////////////////////////////////////////////////*/

    /// @notice Lost-wallet or court-order recovery. TRUST ASSUMPTION: owner can move shares between wallets.
    ///         `to` must be approved. Works even if `from` is frozen or transfers are paused.
    function forceTransfer(address from, address to, uint256 amount, bytes32 reasonHash) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        if (from == saleContract) revert CannotForceFromSaleContract();
        _forcing = true;
        _transfer(from, to, amount);
        _forcing = false;
        emit ForceTransferred(from, to, amount, reasonHash);
    }

    /// @notice Emergency pause. Blocks share TRANSFERS only; never rent claims.
    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    /*//////////////////////////////////////////////////////////////
                           TRANSFER RULES (hook)
    //////////////////////////////////////////////////////////////*/

    function _update(address from, address to, uint256 value) internal override {
        if (from == address(0)) {
            // Mint: only ever to the sale contract (at creation).
            if (to != saleContract) revert InvalidMint();
        } else if (to == address(0)) {
            // Burn: only the sale contract, only its own unsold shares (closeOffering).
            if (msg.sender != saleContract || from != saleContract) revert InvalidBurn();
        } else {
            if (!_forcing) {
                if (paused()) revert EnforcedPause();
                if (registry.isFrozen(from)) revert SenderFrozen();
            }
            // Recipient must be approved. The sender need not be, so an expired holder can still sell.
            if (to != saleContract && !registry.isApproved(to)) revert RecipientNotApproved();
        }

        // Settle rent for both sides BEFORE their balances change.
        if (from != address(0)) _settleRent(from);
        if (to != address(0)) _settleRent(to);

        super._update(from, to, value);
    }
}
