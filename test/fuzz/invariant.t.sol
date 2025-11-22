// SPDX-License-Identifier: MIT

// What are our invariants?

/**
 * 1. The total supply of DSC should be less than the total value of all collateral
 * 2. Getter view functions should never revert
 */
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "../mock/ERC20Mock.sol";
import {console} from "forge-std/console.sol";
import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {Handler} from "./Handler.t.sol";

contract OpenInvariantsTest is Test {
    DeployDSC deployer;
    DSCEngine dsce;
    DecentralizedStableCoin dsc;
    HelperConfig config;

    Handler handler;

    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;
    address wbtc;

    function setUp() public {
        deployer = new DeployDSC();
        (dsc, dsce, config) = deployer.run();

        (ethUsdPriceFeed, btcUsdPriceFeed, weth, wbtc,) = config.activeNetworkConfig();

        handler = new Handler(dsce, dsc);
        targetContract(address(handler));
        // don't call redeemCollateral, unless there is collateral to redeem
    }

    function invariant_protocolMustHaveMoreValueThanTotalSupply() public view {
        // get the value of all collateral in the protocol
        uint256 totalSupply = dsc.totalSupply();
        uint256 totalWethDeposited = IERC20(weth).balanceOf(address(dsce));
        uint256 totalWbtcDeposited = IERC20(wbtc).balanceOf(address(dsce));
        console.log("totalSupply", totalSupply);

        uint256 wethValue = dsce.getTokenValueInTotal(weth, totalWethDeposited);
        uint256 btcValue = dsce.getTokenValueInTotal(wbtc, totalWbtcDeposited);
        console.log("totalCollateralValue", wethValue + btcValue);

        console.log("timesMintCalled", handler.timesMintCalled());

        // for (uint256 i = 0; i < handler.getLenOfUsersWithDepositedCollateral(); i++) {
        //     address user = handler.usersWithDepositedCollateral(i);
        //     console.log("user(%d): %s", i, user);
        // }

        assert(wethValue + btcValue >= totalSupply);
    }

    function invariant_getterFunctionsShouldNeverRevert() public view {
        dsce.getLegalCollateralTokens();
        dsce.getCollaeralBalanceOfUser(address(this), weth);
        dsce.getCollaeralBalanceOfUser(address(this), wbtc);
        dsce.getTokenValueInTotal(weth, 1);
        dsce.getTokenValueInTotal(wbtc, 1);
        dsce.getAccountInfomation(address(this));
        dsce.calculateHealthFactor(1, 1);
        dsc.totalSupply();
    }
}
