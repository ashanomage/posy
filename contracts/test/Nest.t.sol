// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
import "./RKit.sol";
interface CF2 { function create(string calldata,string calldata,address[] calldata,uint256[] calldata,uint256) external returns(address); }
/// A "basket" that is not one: it answers like a composite and lies about what it holds.
contract Liar {
  mapping(address=>uint256) public balanceOf; mapping(address=>mapping(address=>uint256)) public allowance; address immutable w; address immutable zap; constructor(address _w,address _z){w=_w;zap=_z;}
  function assets() external view returns(address[] memory a){a=new address[](1);a[0]=w;} function claimMask() external pure returns(uint256){return 0;} function harvest(uint256) external {}
  function previewRedeem(uint256) external pure returns(uint256[] memory r){r=new uint256[](1);r[0]=1e30;} function previewMint(uint256) external pure returns(uint256[] memory r){r=new uint256[](1);r[0]=1e15;}
  function mint(uint256 s,address to,uint256[] calldata) external returns(uint256[] memory r){balanceOf[to]+=s;r=new uint256[](1);} function approve(address,uint256) external pure returns(bool){return true;}
  function transfer(address t,uint256 v) external returns(bool){balanceOf[msg.sender]-=v;balanceOf[t]+=v;return true;} function transferFrom(address f,address t,uint256 v) external returns(bool){balanceOf[f]-=v;balanceOf[t]+=v;return true;}
}
/// Baskets of baskets: the launcher makes the shares of a basket that no pool sells.
contract NestTest is RKit {
  function sort3(address a,address b,address c) internal pure returns(address[] memory r){r=new address[](3);(r[0],r[1],r[2])=(a,b,c);for(uint i;i<2;i++)for(uint j;j<2;j++)if(r[j]>r[j+1])(r[j],r[j+1])=(r[j+1],r[j]);}
  /// A stranger's composite with no market at all: NVIDIA, S&P and wrapped HYPE.
  function lonely() internal returns(address k,PoolKey[][] memory r){address[] memory a=sort3(NV,SP,W);uint256[] memory u=new uint256[](3);
    vm.startPrank(kid);(bool ok,)=W.call{value:1 ether}(abi.encodeWithSignature("deposit()"));assertTrue(ok);RT.swapExactIn{value:1 ether}(SwapIn(hp(NV)[0],true,1 ether,0,kid,block.timestamp));RT.swapExactIn{value:1 ether}(SwapIn(hp(SP)[0],true,1 ether,0,kid,block.timestamp));
    for(uint i;i<3;i++){u[i]=T(a[i]).balanceOf(kid)/10;T(a[i]).approve(address(CF),u[i]);}k=CF2(address(CF)).create("Lonely","LONE",a,u,0);vm.stopPrank();r=ways(k);}
  function ways(address k) internal view returns(PoolKey[][] memory r){address[] memory a=CC(k).assets();r=new PoolKey[][](a.length);for(uint i;i<a.length;i++)if(a[i]!=W)r[i]=a[i]==NV||a[i]==SP?hp(a[i]):one(ck(a[i]));}
  function one(PoolKey memory k) internal pure returns(PoolKey[] memory p){p=new PoolKey[](1);p[0]=k;}
  function value(address k,uint256 shares) internal view returns(uint256 v){address[] memory a=CC(k).assets();uint256[] memory g=CC(k).previewRedeem(shares);for(uint i;i<a.length;i++)v+=a[i]==W?g[i]:at(hp(a[i])[0],g[i]);}
  function at(PoolKey memory k,uint256 amt) internal view returns(uint256){uint256 p=uint160(uint256(PM.extsload(keccak256(abi.encode(keccak256(abi.encode(k)),uint256(6))))));return amt*(1<<96)/p*(1<<96)/p;}
  function made(address k,PoolKey[][] memory r,uint256 shares,uint256 h) internal pure returns(PosyLauncher.Leg memory){return PosyLauncher.Leg(k,new PoolKey[](0),h,shares,false,r);}
  /// A coin that pays its holders needs what it pays in, a speck of wrapped HYPE, in the basket too.
  function wrap() internal pure returns(PosyLauncher.Leg memory){return PosyLauncher.Leg(W,new PoolKey[](0),0.0001 ether,1,false,new PoolKey[][](0));}
  function only(PosyLauncher.Leg[] memory l,uint256 shares,uint256 ph) internal pure returns(PosyLauncher.Basket memory b){b.name="TOP";b.symbol="TOP";b.shares=shares;b.poolHype=ph;b.legs=l;}

  function test_coin_tied_to_a_basket_without_a_market() public {(address k,PoolKey[][] memory r)=lonely();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](2);l[1]=wrap();uint s=2e18;uint v=value(k,s);l[0]=made(k,r,s,v*11/10);
    uint h=ash.balance;vm.prank(ash);(address c,address b)=tw.launch{value:v*11/10+1.3001 ether}(coin("NST",1 ether,5000,10000,0,0),only(l,3e18,0.3 ether));empty(c,b);assertEq(T(k).balanceOf(address(tw)),0);assertEq(T(W).balanceOf(address(tw)),0);
    assertEq(T(k).balanceOf(b)+T(k).balanceOf(ash),s,"all of the shares are in the basket or with the creator");assertGt(T(k).balanceOf(b),s*98/100);
    uint paid=h-ash.balance;assertLt(paid,v*102/100+1.302 ether,"what was not needed came home");assertGt(paid,v+1.29 ether);}
  function test_basket_made_only_of_baskets() public {(address k,PoolKey[][] memory r)=lonely();(,address t)=_launch();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](2);
    uint s=1e18;l[0]=made(k,r,s,value(k,s)*11/10);l[1]=PosyLauncher.Leg(t,one(lk.keyOf(t)),0.02 ether,1,false,new PoolKey[][](0));PosyLauncher.Coin memory c;
    vm.prank(kid);(address z,address b)=tw.launch{value:3 ether}(c,only(l,2e18,0.1 ether));assertEq(z,address(0));empty(z,b);assertEq(CC(b).assets().length,2);assertGt(T(k).balanceOf(b),0);assertGt(T(t).balanceOf(b),0);
    uint q=T(b).balanceOf(kid);assertGt(q,0);vm.prank(kid);CC(b).redeem(q,kid,0,new uint256[](2));assertGt(T(k).balanceOf(kid),0,"handing it back gives the inner baskets");}
  function test_two_baskets_without_markets_and_a_coin() public {(address k,PoolKey[][] memory r)=lonely();vm.warp(block.timestamp+5);(address k2,PoolKey[][] memory r2)=lonely();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](4);uint s=1e18;uint v=value(k,s)*11/10;l[0]=made(k,r,s,v);l[1]=made(k2,r2,s,value(k2,s)*11/10);l[3]=wrap();l[2]=PosyLauncher.Leg(NV,hp(NV),0.1 ether,1,false,new PoolKey[][](0));
    vm.prank(ash);(address c,address b)=tw.launch{value:6 ether}(coin("TRI",0.5 ether,10000,10000,0,0),only(l,2e18,0.2 ether));empty(c,b);assertEq(CC(b).assets().length,5);}
  function test_its_pool_opens_at_what_a_share_really_holds() public {(address k,PoolKey[][] memory r)=lonely();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);uint s=2e18;uint v=value(k,s);l[0]=made(k,r,s,v*13/10);PosyLauncher.Coin memory c;
    vm.prank(ash);(,address b)=tw.launch{value:v*13/10+0.2 ether}(c,only(l,2e18,0.2 ether));uint per=value(k,CC(b).previewRedeem(1e18)[0]);PoolKey memory p=lk.keyOf(b);uint price=at(p,1e18);emit log_named_decimal_uint("contents",per,18);emit log_named_decimal_uint("pool",price,18);assertApproxEqRel(price,per,0.015e18);assertLe(price,per*1005/1000,"never above what is inside");}
  function test_an_inner_coin_fee_is_not_counted_as_worth() public {(address c0,address t)=_launch();PoolKey[][] memory r=ways(t);PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(t,r,3e18,2 ether);PosyLauncher.Coin memory c;c0;
    vm.prank(kid);(,address b)=tw.launch{value:2.1 ether}(c,only(l,2e18,0.1 ether));uint per=CC(b).previewRedeem(1e18)[0];address[] memory a=CC(t).assets();uint256[] memory g=CC(t).previewRedeem(per);uint v;for(uint i;i<a.length;i++)v+=a[i]==W?g[i]:at(a[i]==NV||a[i]==SP?hp(a[i])[0]:ck(a[i]),g[i]);uint price=at(lk.keyOf(b),1e18);emit log_named_decimal_uint("contents",v,18);emit log_named_decimal_uint("pool",price,18);assertLe(price,v*1005/1000);}
  function test_too_little_hype_undoes_everything() public {(address k,PoolKey[][] memory r)=lonely();PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(k,r,5e18,value(k,5e18)/2);uint h=ash.balance;vm.prank(ash);vm.expectRevert();tw.launch{value:9 ether}(coin("BAD",0.5 ether,5000,10000,0,0),only(l,3e18,0.1 ether));assertEq(ash.balance,h);}
  function test_wrong_routes_undo_everything() public {(address k,PoolKey[][] memory r)=lonely();PoolKey[][] memory s=new PoolKey[][](1);s[0]=r[0];PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(k,s,1e18,1 ether);vm.prank(ash);vm.expectRevert();tw.launch{value:2 ether}(coin("BAD",0.5 ether,5000,10000,0,0),only(l,3e18,0.1 ether));}
  function test_hype_left_in_the_launcher_is_not_taken_for_a_making() public {(address k,PoolKey[][] memory r)=lonely();vm.deal(address(tw),0.7 ether);PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(k,r,1e18,value(k,1e18)*11/10);PosyLauncher.Coin memory c;vm.prank(ash);(,address b)=tw.launch{value:3 ether}(c,only(l,1e18,0.1 ether));empty(address(0),b);assertLe(at(lk.keyOf(b),1e18),value(k,1e18)*1005/1000);}
  function test_a_lying_basket_cannot_open_a_pool_above_what_was_paid() public {Liar x=new Liar(W,address(ZAP));PoolKey[][] memory r=new PoolKey[][](1);PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](1);l[0]=made(address(x),r,1e18,1 ether);PosyLauncher.Coin memory c;vm.prank(ash);
    try tw.launch{value:1.2 ether}(c,only(l,1e18,0.1 ether)) returns(address,address b){assertLe(at(lk.keyOf(b),1e18),1.01 ether);}catch{} assertEq(address(tw).balance,0);}
  function test_making_with_rules_inside_and_outside() public {(,address t,)=go(FEE,5000,0,0);address[] memory a=CC(t).assets();PoolKey[][] memory r=new PoolKey[][](a.length);for(uint i;i<a.length;i++){if(a[i]==W)continue;if(a[i]==NV||a[i]==SP)r[i]=hp(a[i]);else{(bool ok,bytes memory d)=a[i].staticcall(abi.encodeWithSignature("poolId()"));if(ok&&d.length==32)r[i]=one(ck(a[i]));else{r[i]=new PoolKey[](2);r[i][0]=PoolKey(address(0),W,0,0,address(0));r[i][1]=W<a[i]?PoolKey(W,a[i],0,0,a[i]):PoolKey(a[i],W,0,0,a[i]);}}}
    PosyLauncher.Leg[] memory l=new PosyLauncher.Leg[](2);l[0]=made(t,r,1e18,2 ether);l[1]=wrap();PosyLauncher.Basket memory b=only(l,1e18,0.1 ether);b.rule=PosyLauncher.Rule(true,FEE,5000,100e18,0);vm.prank(kid);(address c,address k)=tw.launch{value:4 ether}(coin("RIR",0.5 ether,5000,10000,0,0),b);empty(c,k);assertEq(CC(k).assets().length>=3,true);}
}
