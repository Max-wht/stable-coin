// SPDX-License-Identifier: MIT

pragma solidity ^0.8.30;

import {DecentralizedStableCoin} from "./DecentralizedStableCoin.sol";
import {ReentrancyGuard} from "lib/openzeppelin-contracts/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "lib/forge-std/src/interfaces/IERC20.sol";
import {AggregatorV3Interface} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {OracleLib} from "./libraries/OracleLib.sol";

/*
@title DSCEngine
@author @Max
@notice This contract is the main contract for the DSCEngine
it handle all the logic 
*/
contract DSCEngine is ReentrancyGuard {
    /*//////////////////////////////////////////////////////////////
                                 ERROR
    //////////////////////////////////////////////////////////////*/

    error DSCEngine__MustBeMoreThanZero();
    error DSCEngine__TokenAddressAndPriceFeedAddressLengthsMustBeTheSame();
    error DSCEngine__TokenNotAllowed();
    error DSCEngine__TransferFailed();
    error DSCEngine__MintDSCFailed();
    error DSCEngine__HealthFactorIsBroken(address user, uint256 healthFactor);
    error DSCEngine__PriceFeedNotWorking(address token); // return < 0
    error DSCEngine__HealthFactorNotImproved();
    error DSCEngine__HealthFactorIsNotBroken(
        address user,
        uint256 healthFactor
    );
    error DSCEngine__NotEnoughDSC();

    /*//////////////////////////////////////////////////////////////
                                  TYPE
    //////////////////////////////////////////////////////////////*/

    using OracleLib for AggregatorV3Interface;

    /*//////////////////////////////////////////////////////////////
                            STATE VARIABLES
    //////////////////////////////////////////////////////////////*/

    DecentralizedStableCoin private immutable i_dsc;

    // chain link price feed return 1e8, so we need to multiply 1e10 to get 1e18
    uint256 private constant ADDITIONAL_FEED_PRECISION = 1e10;

    // standard precision is 1e18
    uint256 private constant PRECISION = 1e18;

    uint256 private constant LIQUIDATION_THRESHOLD = 50;

    uint256 private constant LIQUIDATION_PRECISION = 100;

    uint256 private constant LIQUIDATION_BONUS = 10; // 10%

    uint256 private constant MIN_HEALTH_FACTOR = 1e18; // 1 ether

    // pricefeed = chainlink price feed address
    mapping(address token => address priceFeed) private priceFeeds;

    /**
     * user : {
     *  wETH : 100,
     *  wBTC : 100,
     * }
     */
    mapping(address user => mapping(address token => uint256 amount))
        private collateralDeposited;

    // how many dsc the user hold (user can mint and burn dsc)
    mapping(address user => uint256 amountDscMinted) private dscMinted;

    // wETH or wBTC which is the collateral of our DSC token
    address[] private collateralTokens;

    /*//////////////////////////////////////////////////////////////
                                 EVENT
    //////////////////////////////////////////////////////////////*/

    event CollateralDeposited(
        address indexed user,
        address indexed token,
        uint256 indexed amount
    );

    event CollateralRedeemed(
        address indexed redeemedFrom,
        address indexed redeemedTo,
        address indexed token,
        uint256 amount
    );

    /*//////////////////////////////////////////////////////////////
                                MODIFIER
    //////////////////////////////////////////////////////////////*/

    modifier moreThanZero(uint256 value) {
        if (value <= 0) {
            revert DSCEngine__MustBeMoreThanZero();
        }
        _;
    }

    modifier isAllowedToken(address token) {
        if (priceFeeds[token] == address(0)) {
            revert DSCEngine__TokenNotAllowed();
        }
        _;
    }

    /*//////////////////////////////////////////////////////////////
                               FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    constructor(
        address[] memory tokenAddress,
        address[] memory priceFeedAddress,
        address dscAddress
    ) {
        if (tokenAddress.length != priceFeedAddress.length) {
            revert DSCEngine__TokenAddressAndPriceFeedAddressLengthsMustBeTheSame();
        }

        for (uint256 i = 0; i < tokenAddress.length; i++) {
            priceFeeds[tokenAddress[i]] = priceFeedAddress[i];
            collateralTokens.push(tokenAddress[i]);
        }
        i_dsc = DecentralizedStableCoin(dscAddress);
    }

    /*//////////////////////////////////////////////////////////////
                            External Functions
    //////////////////////////////////////////////////////////////*/

    /**
     * @notice Follows CEI
     * @param tokenCollateralAddress The address of the collateral token
     * @param amountCollateral The amount of collateral to deposit
     * @param amountDSCToMint The amount of DSC to mint
     */
    function depositCollateralAndMintDSC(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        uint256 amountDSCToMint
    )
        external
        moreThanZero(amountCollateral)
        moreThanZero(amountDSCToMint)
        isAllowedToken(tokenCollateralAddress)
        nonReentrant
    {
        depositCollateral(tokenCollateralAddress, amountCollateral);
        mintDSC(amountDSCToMint);
    }

    /**
     * @notice follows CEI
     * @param tokenCollateralAddress The address of the collateral token
     * @param amountCollateral The amount of collateral to deposit
     */
    function depositCollateral(
        address tokenCollateralAddress,
        uint256 amountCollateral
    )
        public
        moreThanZero(amountCollateral)
        isAllowedToken(tokenCollateralAddress)
        nonReentrant
    {
        collateralDeposited[msg.sender][
            tokenCollateralAddress
        ] += amountCollateral;
        emit CollateralDeposited(
            msg.sender,
            tokenCollateralAddress,
            amountCollateral
        );
        bool s = IERC20(tokenCollateralAddress).transferFrom(
            msg.sender,
            address(this),
            amountCollateral
        );
        if (!s) {
            revert DSCEngine__TransferFailed();
        }
    }

    /**
     * @notice 用户取回质押 ==> 燃烧DSC
     * @param tokenCollateralAddress 代币合约address
     * @param amountCollateral 质押品数量
     * @param amountOfDSCToBurn 燃烧的DSC数量
     */
    function redeemCollateralForDSC(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        uint256 amountOfDSCToBurn
    )
        external
        moreThanZero(amountCollateral)
        moreThanZero(amountOfDSCToBurn)
        nonReentrant
    {
        redeemCollateral(tokenCollateralAddress, amountCollateral);
        burnDSC(amountOfDSCToBurn);
    }

    /**
     * 回收质押品(e.g wETH or wBTC)
     * @param tokenCollateralAddress 代币合约address
     * @param amountCollateral 质押品数量
     */
    function redeemCollateral(
        address tokenCollateralAddress,
        uint256 amountCollateral
    ) public moreThanZero(amountCollateral) {
        _redeemCollateral(
            tokenCollateralAddress,
            amountCollateral,
            msg.sender,
            msg.sender
        );
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /**
     * @notice 用户取回质押 ==> 燃烧DSC
     * @param amount The amount of DSC to burn
     */
    function burnDSC(uint256 amount) public moreThanZero(amount) {
        _burnDSC(amount, msg.sender, msg.sender);
        _revertIfHealthFactorIsBroken(msg.sender);
    }

    /**
     * @notice Mints DSC to the caller
     * @param amountDscToMint The amount of DSC to mint
     */
    function mintDSC(
        uint256 amountDscToMint
    ) public moreThanZero(amountDscToMint) nonReentrant {
        dscMinted[msg.sender] += amountDscToMint;
        // if they mint too much
        _revertIfHealthFactorIsBroken(msg.sender);
        bool minted = i_dsc.mint(msg.sender, amountDscToMint);
        if (!minted) {
            revert DSCEngine__MintDSCFailed();
        }
    }

    /**
     * 当用户过去用100美元对应的ETH兑换了75DSC， 现在的ETH价格下跌了，用户抵押的ETH价值只有50美元，
     * 但是用户还欠着75DSC， 这时候需要liquidate来cover用户的债务
     * @param collateralAddress 代币合约address
     * @param user 用户address
     * @param debtToCover 需要cover的债务数量
     */
    function liquidate(
        address collateralAddress,
        address user,
        uint256 debtToCover
    ) external moreThanZero(debtToCover) nonReentrant {
        uint256 startingUserHealthFactor = _healthFactor(user);
        if (startingUserHealthFactor >= MIN_HEALTH_FACTOR) {
            revert DSCEngine__HealthFactorIsNotBroken(
                user,
                startingUserHealthFactor
            );
        }
        // 需要去燃烧用户多余的DSC
        // 需要去回收用户多余的抵押品
        // 更新用户的健康因子
        uint256 tokenAmountFromDebtCovered = getTokenAmountFromUsd(
            collateralAddress,
            debtToCover
        );
        // 0.05 ETH
        uint256 bonusCollateral = (tokenAmountFromDebtCovered *
            LIQUIDATION_BONUS) / LIQUIDATION_PRECISION;

        uint256 totalCollateralToRedeem = tokenAmountFromDebtCovered +
            bonusCollateral;
        _redeemCollateral(
            collateralAddress,
            totalCollateralToRedeem,
            user,
            msg.sender
        );
        _burnDSC(debtToCover, user, msg.sender);
        uint256 endingUserHealthFactor = _healthFactor(user);
        if (endingUserHealthFactor < MIN_HEALTH_FACTOR) {
            revert DSCEngine__HealthFactorNotImproved();
        }
        _revertIfHealthFactorIsBroken(user);
    }

    function getHealthFactor() external view {}

    /*//////////////////////////////////////////////////////////////
                    PRIVATE INTERNAL VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    function _burnDSC(
        uint256 amountDSCToBurn,
        address onBehalfOf,
        address dscFrom
    ) private {
        if (dscMinted[onBehalfOf] < amountDSCToBurn) {
            revert DSCEngine__NotEnoughDSC();
        }
        dscMinted[onBehalfOf] -= amountDSCToBurn;
        bool success = i_dsc.transferFrom(
            dscFrom,
            address(this),
            amountDSCToBurn
        );
        if (!success) {
            revert DSCEngine__TransferFailed();
        }
        i_dsc.burn(amountDSCToBurn);
    }

    function _redeemCollateral(
        address tokenCollateralAddress,
        uint256 amountCollateral,
        address from,
        address to
    ) private {
        collateralDeposited[from][tokenCollateralAddress] -= amountCollateral;
        emit CollateralRedeemed(
            from,
            to,
            tokenCollateralAddress,
            amountCollateral
        );
        bool s = IERC20(tokenCollateralAddress).transfer(to, amountCollateral);
        if (!s) {
            revert DSCEngine__TransferFailed();
        }
    }

    function _revertIfHealthFactorIsBroken(address user) internal view {
        // chech if user have enought collateral to cover their debt
        uint256 healthFactor = _healthFactor(user);
        if (healthFactor < MIN_HEALTH_FACTOR) {
            revert DSCEngine__HealthFactorIsBroken(user, healthFactor);
        }
    }

    function _calculateHealthFactor(
        uint256 totalCollateralValue,
        uint256 totalDscMinted
    ) internal view returns (uint256) {
        if (totalDscMinted == 0) {
            return type(uint256).max;
        }
        uint256 healthFactor = (totalCollateralValue * LIQUIDATION_THRESHOLD) /
            LIQUIDATION_PRECISION;
        return (healthFactor * PRECISION) / totalDscMinted;
    }

    function _healthFactor(address user) internal view returns (uint256) {
        // total DSC Minted
        // total collateral value
        (
            uint256 totalDscMinted,
            uint256 totalCollateralValue
        ) = _getAccountInformation(user);
        return _calculateHealthFactor(totalCollateralValue, totalDscMinted);
    }

    function _getAccountInformation(
        address user
    )
        internal
        view
        returns (uint256 totalDscMinted, uint256 totalCollateralValue)
    {
        totalDscMinted = dscMinted[user];
        // totalCollateralValue is USD value of all collateral
        totalCollateralValue = getUserAllCollateralValue(user);
    }

    /*//////////////////////////////////////////////////////////////
                     PUBLIC EXTERNAL VIEW FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /**
     *
     * @param token wETH or wBTC
     * @param usdAmountInWei 1 * 1e18 = 1 USD
     */
    function getTokenAmountFromUsd(
        address token,
        uint256 usdAmountInWei
    ) public view returns (uint256) {
        // price of ETH
        // $ / ETH
        AggregatorV3Interface priceFeed = AggregatorV3Interface(
            priceFeeds[token]
        );
        (, int256 price, , , ) = priceFeed.stalePriceCheck();
        // 1e18 * 1e18 / (1e8 * 1e10) = 1e18
        return
            (usdAmountInWei * PRECISION) /
            (uint256(price) * ADDITIONAL_FEED_PRECISION);
    }

    function getUserAllCollateralValue(
        address user
    ) public view returns (uint256 totalCollateralValue) {
        // loop through collateral tokens, get amount, and map to price to get USD value
        totalCollateralValue = 0;
        for (uint256 i = 0; i < collateralTokens.length; i++) {
            address token = collateralTokens[i];
            uint256 amount = collateralDeposited[user][token];
            totalCollateralValue += getTokenValueInTotal(token, amount);
        }
        return totalCollateralValue;
    }

    function getTokenValueInTotal(
        address token,
        uint256 amount
    ) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(
            priceFeeds[token]
        );
        (, int256 price, , , ) = priceFeed.stalePriceCheck();
        if (price <= 0) {
            revert DSCEngine__PriceFeedNotWorking(token);
        }
        // if 1 ETH = $1000
        // the return value from CL will be 1000 * 1e8
        return
            ((uint256(price) * ADDITIONAL_FEED_PRECISION) * amount) / PRECISION;
    }

    function getAccountInfomation(
        address user
    )
        public
        view
        returns (uint256 totalDscMinted, uint256 totalCollateralValue)
    {
        (totalDscMinted, totalCollateralValue) = _getAccountInformation(user);
    }

    function calculateHealthFactor(
        uint256 totalDscMinted,
        uint256 collateralValueInUsd
    ) external view returns (uint256) {
        return _calculateHealthFactor(totalDscMinted, collateralValueInUsd);
    }

    /*//////////////////////////////////////////////////////////////
                            VARIABLE GETTER
    //////////////////////////////////////////////////////////////*/

    function getLegalCollateralTokens()
        external
        view
        returns (address[] memory)
    {
        return collateralTokens;
    }

    function getCollaeralBalanceOfUser(
        address user,
        address token
    ) external view returns (uint256) {
        return collateralDeposited[user][token];
    }

    function getPriceFeed(address token) external view returns (address) {
        return priceFeeds[token];
    }
}
