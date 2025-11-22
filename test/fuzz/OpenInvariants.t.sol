// // SPDX-License-Identifier: MIT

// // What are our invariants?

// /**
//  * 1. The total supply of DSC should be less than the total value of all collateral
//  * 2. Getter view functions should never revert
//  */
// pragma solidity ^0.8.30;

// import {Test} from "forge-std/Test.sol";
// import {DSCEngine} from "../../src/DSCEngine.sol";
// import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
// import {DeployDSC} from "../../script/DeployDSC.s.sol";
// import {HelperConfig} from "../../script/HelperConfig.s.sol";
// import {ERC20Mock} from "../mock/ERC20Mock.sol";
// import {console} from "forge-std/console.sol";
// import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

// contract OpenInvariantsTest is Test {
//     DeployDSC deployer;
//     DSCEngine dsce;
//     DecentralizedStableCoin dsc;
//     HelperConfig config;

//     address ethUsdPriceFeed;
//     address btcUsdPriceFeed;
//     address weth;
//     address wbtc;

//     function setUp() public {
//         deployer = new DeployDSC();
//         (dsc, dsce, config) = deployer.run();

//         (ethUsdPriceFeed, btcUsdPriceFeed, weth, wbtc,) = config.activeNetworkConfig();
//         targetContract(address(dsce));
//     }

//     function invariant_protocolMustHaveMoreValueThanTotalSupply() public view {
//         // get the value of all collateral in the protocol
//         uint256 totalSupply = dsc.totalSupply();
//         uint256 totalWethDeposited = IERC20(weth).balanceOf(address(dsce));
//         uint256 totalWbtcDeposited = IERC20(wbtc).balanceOf(address(dsce));
//         console.log("totalWethDeposited", totalWethDeposited);
//         console.log("totalWbtcDeposited", totalWbtcDeposited);
//         console.log("totalSupply", totalSupply);

//         uint256 wethValue = dsce.getTokenValueInTotal(weth, totalWethDeposited);
//         uint256 btcValue = dsce.getTokenValueInTotal(wbtc, totalWbtcDeposited);
//         console.log("wethValue", wethValue);
//         console.log("btcValue", btcValue);
//         console.log("totalCollateralValue", wethValue + btcValue);

//         assert(wethValue + btcValue >= totalSupply);
//     }
// }
