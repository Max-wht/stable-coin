// SPDX-License-Identifier: MIT

pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {ERC20Mock} from "../mock/ERC20Mock.sol";
import {console} from "forge-std/console.sol";
import {MockV3Aggregator} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/tests/MockV3Aggregator.sol";

contract Handler is Test {
    DSCEngine dsce;
    DecentralizedStableCoin dsc;

    ERC20Mock weth;
    ERC20Mock wbtc;
    MockV3Aggregator wethUsdPriceFeed;
    MockV3Aggregator wbtcUsdPriceFeed;

    uint256 public timesMintCalled;

    address[] public usersWithDepositedCollateral;

    constructor(DSCEngine _dsce, DecentralizedStableCoin _dsc) {
        dsce = _dsce;
        dsc = _dsc;

        address[] memory legalCollateralTokens = dsce.getLegalCollateralTokens();
        weth = ERC20Mock(legalCollateralTokens[0]);
        wbtc = ERC20Mock(legalCollateralTokens[1]);

        wethUsdPriceFeed = MockV3Aggregator(dsce.getPriceFeed(address(weth)));
        wbtcUsdPriceFeed = MockV3Aggregator(dsce.getPriceFeed(address(wbtc)));
    }

    // price feed

    // function updateCollateralPrice(uint96 newPrice) public {
    //     int256 newPriceInt = int256(uint256(newPrice));
    //     wethUsdPriceFeed.updateAnswer(newPriceInt);
    // }

    // redeem collateral <-

    function mintDSC(uint256 amountDscToMint, uint256 adrressSeed) public {
        vm.assume(usersWithDepositedCollateral.length > 0);
        address sender = usersWithDepositedCollateral[adrressSeed % usersWithDepositedCollateral.length];

        (uint256 totalDscMinted, uint256 totalCollateralValue) = dsce.getAccountInfomation(sender);

        vm.assume(totalCollateralValue > 0);

        uint256 maxDscToMint = (totalCollateralValue / 2) - totalDscMinted;

        if (maxDscToMint == 0) {
            return;
        }

        amountDscToMint = bound(amountDscToMint, 1, maxDscToMint);
        vm.startPrank(sender);
        dsce.mintDSC(amountDscToMint);
        vm.stopPrank();
        timesMintCalled++;
    }

    function depositCollateral(uint256 collateralSeed, uint256 amountCollateral) public {
        ERC20Mock collateralToken = _getCollateralFromSeed(collateralSeed);
        // 限制金额在合理范围内（避免 0 和过大的数）
        vm.assume(amountCollateral > 0);
        amountCollateral = bound(amountCollateral, 1, type(uint80).max);

        // 给 msg.sender mint token
        vm.startPrank(msg.sender);
        collateralToken.mint(msg.sender, amountCollateral);

        // approve DSCEngine 使用这些 token
        collateralToken.approve(address(dsce), amountCollateral);
        dsce.depositCollateral(address(collateralToken), amountCollateral);
        vm.stopPrank();

        usersWithDepositedCollateral.push(msg.sender);
    }

    function redeemCollateral(uint256 collateralSeed, uint256 amountCollateral) public {
        ERC20Mock collateralToken = _getCollateralFromSeed(collateralSeed);
        uint256 maxCollateralToRedeem = dsce.getCollaeralBalanceOfUser(msg.sender, address(collateralToken));

        // 如果用户没有抵押品，直接返回
        if (maxCollateralToRedeem == 0) {
            return;
        }

        amountCollateral = bound(amountCollateral, 1, maxCollateralToRedeem);

        vm.startPrank(msg.sender);
        dsce.redeemCollateral(address(collateralToken), amountCollateral);
        vm.stopPrank();
    }

    /* helper functions */

    function _getCollateralFromSeed(uint256 seed) private view returns (ERC20Mock) {
        if (seed % 2 == 0) {
            return weth;
        } else {
            return wbtc;
        }
    }

    function getLenOfUsersWithDepositedCollateral() public view returns (uint256) {
        return usersWithDepositedCollateral.length;
    }
}
