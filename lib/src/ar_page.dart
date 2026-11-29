/// AR masa sayfası (yalnız bu cihazda, 127.0.0.1'den sunulur; dış kaynak yok).
///  * Android/Chrome: WebXR "immersive-ar" + isabet testi; tahta önce kamerayı
///    izler, dokununca masaya yerleşir. AR yoksa dönen 3B görünüm.
///  * iOS: AR Quick Look bağlantısı (rel="ar", scene.usdz); önizleme resmi
///    3B görünümden alınır.
/// GLB'yi kendi okur (ar_board.dart'ın yazdığı basit yapı) ve WebGL ile çizer.
library;

import 'dart:convert';

String _esc(String s) => const HtmlEscape().convert(s);

/// Betik içine güvenli JSON (</script> kapanışı oluşmasın).
String _js(Object o) => jsonEncode(o).replaceAll('<', r'\u003c');

/// [texts]: place, noar, start, drag, open.
String arPage({required String title, required String lang, required Map<String, String> texts}) {
  String t(String k) => _esc(texts[k] ?? '');
  const rtl = {'ar', 'fa', 'he', 'ur'};
  return '''<!DOCTYPE html>
<html lang="${_esc(lang)}" dir="${rtl.contains(lang) ? 'rtl' : 'ltr'}"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no">
<title>${_esc(title)}</title>
<style>
html,body{margin:0;height:100%;background:#1b1712;color:#f4efe6;font:16px system-ui,sans-serif;overflow:hidden}
canvas{position:fixed;inset:0;width:100%;height:100%;touch-action:none}
#ov{position:fixed;left:0;right:0;bottom:0;padding:18px 16px 28px;display:flex;flex-direction:column;align-items:center;gap:12px;background:linear-gradient(transparent,#000a)}
#msg{text-align:center;max-width:520px;font-weight:600;text-shadow:0 1px 3px #000}
button,#ql{border:0;border-radius:28px;background:#ffb347;color:#1b1712;font-weight:800;font-size:18px;padding:14px 30px;min-height:52px}
#ql{display:none;padding:0;overflow:hidden;background:none}
#ql img{display:block;width:220px;height:140px;object-fit:cover;border-radius:20px;border:3px solid #ffb347}
#ql span{display:block;text-align:center;margin-top:6px;color:#ffb347;font-weight:800}
.hide{display:none!important}
</style></head><body>
<canvas id="c"></canvas>
<div id="ov"><div id="msg">${t('drag')}</div>
<button id="go" class="hide">${t('start')}</button>
<a id="ql" rel="ar" href="scene.usdz"><img id="qi" alt=""><span>${t('open')}</span></a></div>
<script>
(function(){
'use strict';
var T=${_js({'place': texts['place'] ?? '', 'noar': texts['noar'] ?? ''})};
window.__still=location.search.indexOf('still')>=0;
var cv=document.getElementById('c'),msg=document.getElementById('msg'),go=document.getElementById('go');
var gl=cv.getContext('webgl',{antialias:true,preserveDrawingBuffer:true,xrCompatible:true});
var prog,parts=[],loc={},yaw=0.6,pitch=0.75,dist=0.75,model=ident();
function ident(){return [1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]}
function mul(a,b){var o=new Array(16);for(var i=0;i<4;i++)for(var j=0;j<4;j++){var s=0;for(var k=0;k<4;k++)s+=a[k*4+j]*b[i*4+k];o[i*4+j]=s}return o}
function persp(f,a,n,fa){var t=1/Math.tan(f/2);return [t/a,0,0,0,0,t,0,0,0,0,(fa+n)/(n-fa),-1,0,0,2*fa*n/(n-fa),0]}
function look(e,c){var z=[e[0]-c[0],e[1]-c[1],e[2]-c[2]],l=Math.hypot(z[0],z[1],z[2]);z=[z[0]/l,z[1]/l,z[2]/l];
 var x=[z[2],0,-z[0]];l=Math.hypot(x[0],x[2])||1;x=[x[0]/l,0,x[2]/l];var y=[z[1]*x[2]-z[2]*x[1],z[2]*x[0]-z[0]*x[2],z[0]*x[1]-z[1]*x[0]];
 return [x[0],y[0],z[0],0,x[1],y[1],z[1],0,x[2],y[2],z[2],0,-(x[0]*e[0]+x[1]*e[1]+x[2]*e[2]),-(y[0]*e[0]+y[1]*e[1]+y[2]*e[2]),-(z[0]*e[0]+z[1]*e[1]+z[2]*e[2]),1]}
function sh(type,src){var s=gl.createShader(type);gl.shaderSource(s,src);gl.compileShader(s);return s}
function setup(){
 prog=gl.createProgram();
 gl.attachShader(prog,sh(gl.VERTEX_SHADER,'attribute vec3 p;attribute vec3 n;uniform mat4 M,V,P;varying float l;void main(){vec3 nn=normalize(mat3(M)*n);l=0.38+0.62*max(dot(nn,normalize(vec3(0.35,1.0,0.45))),0.0);gl_Position=P*V*M*vec4(p,1.0);}'));
 gl.attachShader(prog,sh(gl.FRAGMENT_SHADER,'precision mediump float;uniform vec3 col;varying float l;void main(){gl_FragColor=vec4(col*l,1.0);}'));
 gl.linkProgram(prog);gl.useProgram(prog);
 ['M','V','P','col'].forEach(function(k){loc[k]=gl.getUniformLocation(prog,k)});
 loc.p=gl.getAttribLocation(prog,'p');loc.n=gl.getAttribLocation(prog,'n');
 gl.getExtension('OES_element_index_uint');
}
function parse(buf){
 var dv=new DataView(buf),jl=dv.getUint32(12,true),js=JSON.parse(new TextDecoder().decode(new Uint8Array(buf,20,jl))),bo=20+jl+8;
 function acc(i){var a=js.accessors[i],v=js.bufferViews[a.bufferView],o=bo+(v.byteOffset||0);
  if(a.componentType===5126)return new Float32Array(buf.slice(o,o+a.count*12));
  if(a.componentType===5123)return new Uint16Array(buf.slice(o,o+a.count*2));return new Uint32Array(buf.slice(o,o+a.count*4))}
 js.meshes[0].primitives.forEach(function(pr){
  var c=js.materials[pr.material].pbrMetallicRoughness.baseColorFactor,ix=acc(pr.indices);
  var bp=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,bp);gl.bufferData(gl.ARRAY_BUFFER,acc(pr.attributes.POSITION),gl.STATIC_DRAW);
  var bn=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,bn);gl.bufferData(gl.ARRAY_BUFFER,acc(pr.attributes.NORMAL),gl.STATIC_DRAW);
  var bi=gl.createBuffer();gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,bi);gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,ix,gl.STATIC_DRAW);
  parts.push({bp:bp,bn:bn,bi:bi,n:ix.length,t:ix instanceof Uint16Array?gl.UNSIGNED_SHORT:gl.UNSIGNED_INT,c:[c[0],c[1],c[2]]});
 });
}
function draw(V,P,M){
 gl.useProgram(prog);gl.enable(gl.DEPTH_TEST);
 gl.uniformMatrix4fv(loc.V,false,V);gl.uniformMatrix4fv(loc.P,false,P);gl.uniformMatrix4fv(loc.M,false,M);
 parts.forEach(function(p){
  gl.bindBuffer(gl.ARRAY_BUFFER,p.bp);gl.enableVertexAttribArray(loc.p);gl.vertexAttribPointer(loc.p,3,gl.FLOAT,false,0,0);
  gl.bindBuffer(gl.ARRAY_BUFFER,p.bn);gl.enableVertexAttribArray(loc.n);gl.vertexAttribPointer(loc.n,3,gl.FLOAT,false,0,0);
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,p.bi);gl.uniform3fv(loc.col,p.c);gl.drawElements(gl.TRIANGLES,p.n,p.t,0);
 });
}
// 3B önizleme (AR yoksa ya da başlamadan önce): sürükleyerek döndür.
var xr=null,raf=0,drag=null;
function frame3d(){
 var w=cv.clientWidth*devicePixelRatio,h=cv.clientHeight*devicePixelRatio;if(cv.width!==w||cv.height!==h){cv.width=w;cv.height=h}
 gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.viewport(0,0,w,h);gl.clearColor(0.106,0.09,0.07,1);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
 var dd=dist*Math.max(1,1.15*h/w);var e=[Math.sin(yaw)*Math.cos(pitch)*dd,Math.sin(pitch)*dd,Math.cos(yaw)*Math.cos(pitch)*dd];
 draw(look(e,[0,0.02,0]),persp(0.8,w/h,0.02,10),ident());
 if(!drag&&!xr&&!window.__still)yaw+=0.002;
 if(!xr)raf=requestAnimationFrame(frame3d);
}
cv.addEventListener('pointerdown',function(e){drag=[e.clientX,e.clientY]});
window.addEventListener('pointerup',function(){drag=null});
window.addEventListener('pointermove',function(e){if(!drag)return;yaw-=(e.clientX-drag[0])*0.01;pitch=Math.max(0.15,Math.min(1.45,pitch+(e.clientY-drag[1])*0.01));drag=[e.clientX,e.clientY]});
// WebXR AR (Chrome, ARCore): tahta isabet noktasını izler, dokununca sabitlenir.
function startAR(){
 navigator.xr.requestSession('immersive-ar',{requiredFeatures:['hit-test'],optionalFeatures:['dom-overlay'],domOverlay:{root:document.getElementById('ov')}}).then(function(s){
  xr=s;cancelAnimationFrame(raf);go.classList.add('hide');msg.textContent=T.place;
  s.updateRenderState({baseLayer:new XRWebGLLayer(s,gl)});
  var ref,hit,placed=null,last=null;
  s.requestReferenceSpace('viewer').then(function(v){return s.requestHitTestSource({space:v})}).then(function(h){hit=h});
  s.requestReferenceSpace('local').then(function(r){ref=r;s.requestAnimationFrame(onFrame)});
  s.addEventListener('select',function(){if(last){placed=last;msg.textContent=''}});
  s.addEventListener('end',function(){xr=null;go.classList.remove('hide');msg.textContent='';frame3d()});
  function onFrame(t,f){
   s.requestAnimationFrame(onFrame);
   var pose=f.getViewerPose(ref);if(!pose)return;
   var L=s.renderState.baseLayer;gl.bindFramebuffer(gl.FRAMEBUFFER,L.framebuffer);gl.clear(gl.DEPTH_BUFFER_BIT);
   if(!placed&&hit){var r=f.getHitTestResults(hit);if(r.length){var hp=r[0].getPose(ref).transform.position,cp=pose.transform.position;
     var a=Math.atan2(cp.x-hp.x,cp.z-hp.z),c=Math.cos(a),sn=Math.sin(a);last=[c,0,-sn,0,0,1,0,0,sn,0,c,0,hp.x,hp.y,hp.z,1]}}
   var M=placed||last;if(!M)return;
   pose.views.forEach(function(v){var vp=L.getViewport(v);gl.viewport(vp.x,vp.y,vp.width,vp.height);draw(v.transform.inverse.matrix,v.projectionMatrix,M)});
  }
 }).catch(function(){msg.textContent=T.noar});
}
setup();
fetch('scene.glb').then(function(r){return r.arrayBuffer()}).then(function(b){
 parse(b);frame3d();
 var a=document.createElement('a');
 if(a.relList&&a.relList.supports&&a.relList.supports('ar')){
  // iOS: AR Quick Look. Önizleme resmi 3B görünümden.
  setTimeout(function(){document.getElementById('qi').src=cv.toDataURL('image/jpeg',0.8);document.getElementById('ql').style.display='block'},300);
 }else if(navigator.xr&&navigator.xr.isSessionSupported){
  navigator.xr.isSessionSupported('immersive-ar').then(function(ok){if(ok){go.classList.remove('hide')}else{msg.textContent=T.noar}}).catch(function(){msg.textContent=T.noar});
 }else{msg.textContent=T.noar}
 document.body.setAttribute('data-ready','1');
});
go.addEventListener('click',startAR);
})();
</script></body></html>''';
}
