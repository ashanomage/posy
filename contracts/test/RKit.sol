// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;
// The rules leg, the floor and the feeder: what they promise, and people trying to get round them.
import "./Hard.t.sol";
struct ZSell{address composite;uint256 shares;uint256 skipMask;uint256[] minAssets;PoolKey[][] routes;uint256[] minOut;address to;uint256 deadline;}
interface ZO { function zapOut(ZSell calldata) external returns(uint256[] memory,uint256[] memory); }
interface HK2 { function updateRecipient(bytes32,address) external; function recipientOf(bytes32) external view returns(address); }
/// Mints in kind in one transaction: buys the permission, then mints. Also tries to keep or reuse permissions.
contract Doer {
  receive() external payable {}
  function enter(address b,Rules g,uint256 sh,address[] calldata a) external payable {g.buy{value:g.cost(sh)}(address(this),sh);uint256[] memory m=new uint256[](a.length);for(uint i;i<a.length;i++){m[i]=type(uint256).max;T(a[i]).approve(b,type(uint256).max);}IComposite(b).mint(sh,address(this),m);}
  function mintOnly(address b,uint256 sh,address[] calldata a) external {uint256[] memory m=new uint256[](a.length);for(uint i;i<a.length;i++){m[i]=type(uint256).max;T(a[i]).approve(b,type(uint256).max);}IComposite(b).mint(sh,address(this),m);}
  function hoard(Rules g,uint256 sh) external payable {g.buy{value:g.cost(sh)}(address(this),sh);}
  uint256 mode; Rules g_; uint256 paid; address wrapped;
  function sw(Rules g,int256 amt,uint256 m,address w) external payable {mode=m;g_=g;wrapped=w;IWrapped(w).deposit{value:address(this).balance}();g.swap(address(this),g.token0()==w,amt,0,"");}
  function uniswapV3SwapCallback(int256 a,int256 b,bytes calldata) external {uint256 c=uint256(a>0?a:b);if(mode==0)T(wrapped).transfer(msg.sender,c);else if(mode==1)T(wrapped).transfer(msg.sender,c-1);else if(mode==2)g_.swap(address(this),g_.token0()==wrapped,-1e18,0,"");else if(mode==3)g_.feed{value:0}();}
}
abstract contract RKit is Kit {
  uint256 constant FEE=0.002 ether; Doer me2;
  function ruled(string memory s,uint256 shares,uint256 ph,uint256 fee,uint16 th,uint256 cap,uint64 at) internal pure returns(PosyLauncher.Basket memory b){b=basket(s,shares,ph);b.rule=PosyLauncher.Rule(true,fee,th,cap,at);}
  function go(uint256 fee,uint16 th,uint256 cap,uint64 at) internal returns(address c,address b,Rules g){vm.recordLogs();vm.prank(ash);(c,b)=tw.launch{value:3 ether}(coin("GST",0.5 ether,4000,5000,3000,2000),ruled("GSTB",10e18,0.3 ether,fee,th,cap,at));g=Rules(ghostOf(b));}
  function ghostOf(address b) internal view returns(address){address[] memory a=CC(b).assets();for(uint i;i<a.length;i++)if(tw.book().isGhost(a[i]))return a[i];return address(0);}
  function routes(address b,address c,Rules g) internal view returns(PoolKey[][] memory r){address[] memory A=CC(b).assets();r=new PoolKey[][](A.length);for(uint i;i<A.length;i++){if(A[i]==W)continue;if(A[i]==address(g)){r[i]=new PoolKey[](2);r[i][0]=PoolKey(address(0),W,0,0,address(0));(address x,address y)=W<A[i]?(W,A[i]):(A[i],W);r[i][1]=PoolKey(x,y,0,0,A[i]);}else{r[i]=new PoolKey[](1);r[i][0]=A[i]==c?ck(c):hp(A[i])[0];}}}
  function zap(address b,address c,Rules g,uint256 sh,address who) internal {uint n=CC(b).assets().length;uint256[] memory m=new uint256[](n);for(uint i;i<n;i++)m[i]=3 ether;PoolKey[][] memory r=routes(b,c,g);vm.prank(who);ZAP.zapIn{value:8 ether}(ZBuy(b,sh,r,m,who,block.timestamp));}

  function _stock(address b,address[] memory A) internal returns(Doer d){d=new Doer();vm.deal(address(d),1 ether);uint256[] memory p=CC(b).previewRedeem(5e18);for(uint i;i<A.length;i++)if(!tw.book().isGhost(A[i]))deal(A[i],address(d),p[i]*2+1);}
}
