// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "../mock/ERC20Mock.sol";
import {console} from "forge-std/console.sol";

contract DSCEngineTest is Test {
    DeployDSC public deployer;
    DSCEngine public dsce;
    DecentralizedStableCoin public dsc;
    HelperConfig public config;

    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;
    address wbtc;
    address public USER = makeAddr("user");
    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_USER_BALANCE = 100 ether;

    function setUp() public {
        deployer = new DeployDSC();
        (dsc, dsce, config) = deployer.run();

        (ethUsdPriceFeed, btcUsdPriceFeed, weth, wbtc,) = config.activeNetworkConfig();

        if (block.chainid == 31337) {
            vm.deal(USER, STARTING_USER_BALANCE);
        }
        ERC20Mock(weth).mint(USER, STARTING_USER_BALANCE);
        ERC20Mock(wbtc).mint(USER, STARTING_USER_BALANCE);
    }

    /*//////////////////////////////////////////////////////////////
                             TEST FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /* constructor test */

    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testConstructor() public {
        // tokenAddress.length != priceFeedAddress.length
        tokenAddresses.push(weth);
        priceFeedAddresses.push(ethUsdPriceFeed);
        priceFeedAddresses.push(btcUsdPriceFeed);

        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressAndPriceFeedAddressLengthsMustBeTheSame.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    /* price test */

    function testGetUsdValue() public view {
        uint256 ethAmount = 15e18;
        uint256 expectedUsd = 30000e18;
        uint256 actualUsd = dsce.getTokenValueInTotal(weth, ethAmount);
        assertEq(actualUsd, expectedUsd);
    }

    function testTokenAmountFromUsd() public view {
        uint256 usdAmount = 100 ether;
        uint256 expectedTokenAmount = 0.05 ether;
        uint256 actualTokenAmount = dsce.getTokenAmountFromUsd(weth, usdAmount);
        assertEq(actualTokenAmount, expectedTokenAmount);
    }

    /* deposit collateral test */

    function testDepositCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);

        vm.expectRevert(DSCEngine.DSCEngine__MustBeMoreThanZero.selector);
        dsce.depositCollateral(weth, 0);

        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock ranToken = new ERC20Mock("RANDOM_TOKEN", "RANDOM", USER, AMOUNT_COLLATERAL);
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__TokenNotAllowed.selector);
        dsce.depositCollateral(address(ranToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    function testCanDepositCollateralAndGetAccountInfo() public depositedCollateral {
        (uint256 totalDscMinted, uint256 totalCollateralValue) = dsce.getAccountInfomation(USER);
        assertEq(totalDscMinted, 0);
        // collateral value in USD is same
        assertEq(totalCollateralValue, dsce.getTokenValueInTotal(weth, AMOUNT_COLLATERAL));
        // collateral value is same as amount of collateral
        assertEq(AMOUNT_COLLATERAL, dsce.getTokenAmountFromUsd(weth, totalCollateralValue));
    }

    /* mintDSC test */

    function testMintDSCSuccess() public depositedCollateral {
        vm.startPrank(USER);
        // mint 10 USD
        dsce.mintDSC(10 ether);
        vm.stopPrank();
        //          /DSC = USD              USD
        (uint256 totalDscMinted, uint256 totalCollateralValue) = dsce.getAccountInfomation(USER);
        assertEq(totalDscMinted, 10 ether);
        assertEq(AMOUNT_COLLATERAL, dsce.getTokenAmountFromUsd(weth, totalCollateralValue)); // same
        assertEq(dsce.getTokenValueInTotal(weth, AMOUNT_COLLATERAL), totalCollateralValue);
    }

    function testMintDSCZero() public {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__MustBeMoreThanZero.selector);
        dsce.mintDSC(0);
        vm.stopPrank();
    }

    function testMintDSCRevertsIfHealthFactorIsBroken() public depositedCollateral {
        vm.startPrank(USER);
        // 10 ETH -> 20,000 USD -> 最多可以铸造 10,000 USD 的 DSC (50%阈值)
        console.log(
            "healthFactor", dsce.calculateHealthFactor(12000 ether, dsce.getTokenValueInTotal(weth, AMOUNT_COLLATERAL))
        );
        vm.expectRevert(); // 期望任何revert（因为healthFactor参数是动态计算的）
        dsce.mintDSC(12000 ether);
        vm.stopPrank();
    }

    /* burnDSC test */

    function testBurnDSCSuccess() public depositedCollateral {
        vm.startPrank(USER);
        dsce.mintDSC(10 ether);
        // 需要批准 DSCEngine 可以使用用户的 DSC 代币
        dsc.approve(address(dsce), 10 ether);
        dsce.burnDSC(10 ether);
        (uint256 totalDscMinted, uint256 totalCollateralValue) = dsce.getAccountInfomation(USER);
        assertEq(totalDscMinted, 0);
        assertEq(totalCollateralValue, dsce.getTokenValueInTotal(weth, AMOUNT_COLLATERAL));
        assertEq(AMOUNT_COLLATERAL, dsce.getTokenAmountFromUsd(weth, totalCollateralValue));
        vm.stopPrank();
    }

    function testBurnDSCZero() public {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__MustBeMoreThanZero.selector);
        dsce.burnDSC(0);
        vm.stopPrank();
    }

    /* redeemCollateral test */
    // be careful about the "nonReentrant" modifier :
    // if the function is not marked as "nonReentrant", it will be called by the user directly
    // don't use 2 or 3 "nonReentrant" modifier functions in the same function

    function testRedeemCollateralSuccess() public depositedCollateral {
        vm.startPrank(USER);
        dsce.mintDSC(100 ether); // mint 100 USD
        dsc.approve(address(dsce), 100 ether);
        dsce.redeemCollateralForDSC(weth, 1, 100 ether);
        vm.stopPrank();
        (uint256 totalDscMinted, uint256 totalCollateralValue) = dsce.getAccountInfomation(USER);
        assertEq(totalDscMinted, 0);
        assertEq(AMOUNT_COLLATERAL - 1, dsce.getTokenAmountFromUsd(weth, totalCollateralValue));
    }
}
