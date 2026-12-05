/* Original, code-native sedan illustration. Coordinates are metres, front +Z.
   This is a vehicle status diagram, not an OEM CAD asset or exact trim replica.
   Three.js is bundled locally under MIT; no remote model or runtime network. */
(function(root){
 'use strict';
 if(!root.document)return;
 function create({host,onPart,onFailure}){
  const T=root.THREE;if(!T){onFailure?.();return null;}
  let renderer;
  try{renderer=new T.WebGLRenderer({alpha:true,antialias:true,powerPreference:'low-power',preserveDrawingBuffer:false});}catch(error){onFailure?.();return null;}
  const gl=renderer.getContext(),debugInfo=gl.getExtension('WEBGL_debug_renderer_info'),gpu=debugInfo?String(gl.getParameter(debugInfo.UNMASKED_RENDERER_WEBGL)):'';
  const software=/SwiftShader|llvmpipe|Software Rasterizer/i.test(gpu);
  document.documentElement.dataset.renderTier=software?'software':'standard';
  renderer.setPixelRatio(software?.85:Math.min(root.devicePixelRatio||1,1.5));renderer.outputColorSpace=T.SRGBColorSpace;renderer.toneMapping=T.ACESFilmicToneMapping;renderer.toneMappingExposure=1.45;
  const canvas=renderer.domElement;canvas.className='vehicle-canvas';canvas.setAttribute('aria-label','立体车型示意，可左右拖动旋转，上下拖动调整角度');canvas.setAttribute('role','img');canvas.tabIndex=0;
  const scene=new T.Scene(),car=new T.Group();scene.add(car);
  const camera=new T.PerspectiveCamera(34,1,.1,60),target=new T.Vector3(0,.73,0);
  scene.add(new T.HemisphereLight(0xe6f2ff,0x5d6170,software?1.2:2.0));
  for(const [color,intensity,x,y,z]of [[0xffffff,3,-3,6,4],[0xb6d6ff,2,4,3,-3],[0xffe2b6,1,-4,2,-4]]){if(software&&x!==-3)continue;const light=new T.DirectionalLight(color,intensity*(software?.45:1));light.position.set(x,y,z);scene.add(light);}
  // A locally generated studio light environment gives metallic reflections.
  const studio=new T.Scene();studio.background=new T.Color(0x909eae);
  const lightPanel=(x,y,z,sx,sy,sz,color)=>{const m=new T.Mesh(new T.BoxGeometry(sx,sy,sz),new T.MeshBasicMaterial({color}));m.position.set(x,y,z);studio.add(m);};
  lightPanel(0,7,0,10,.1,8,0xffffff);lightPanel(-5,2,0,.1,4,8,0xffffff);lightPanel(5,2,-2,.1,3,6,0xcedfff);lightPanel(0,0,-6,10,1,.1,0x26364b);
  if(!software){const pmrem=new T.PMREMGenerator(renderer),env=pmrem.fromScene(studio,.04,.1,30);scene.environment=env.texture;pmrem.dispose();}studio.traverse(n=>{n.geometry?.dispose();n.material?.dispose();});
  // CPU-backed emulator GPUs use a much smaller lighting shader. Real GPUs
  // retain the metallic studio reflections and clear coat.
  const material=options=>software?new T.MeshPhongMaterial({color:options.color,shininess:Math.max(2,(1-options.roughness)*100),specular:0x536577,...Object.fromEntries(Object.entries(options).filter(([k])=>['transparent','opacity','side','depthWrite','emissive','emissiveIntensity'].includes(k))),...(options.transparent?{transparent:false,opacity:1,depthWrite:true}:{})}):new T.MeshStandardMaterial(options);
  const paint=software?material({color:0x405d76,roughness:.3}):new T.MeshPhysicalMaterial({color:0x354e65,metalness:.58,roughness:.27,clearcoat:1,clearcoatRoughness:.18,envMapIntensity:.65});
  const black=material({color:0x11161c,roughness:.68}),rubber=material({color:0x141820,roughness:.9});
  const chrome=material({color:0xa9bacb,metalness:.85,roughness:.29});
  const glass=material({color:0x101e2c,metalness:.12,roughness:.2,transparent:true,opacity:.94,side:T.DoubleSide,depthWrite:false,envMapIntensity:.7});
  const interior=material({color:0x232a31,roughness:.87});
  const white=material({color:0xf0f7ff,emissive:0xaac6e8,emissiveIntensity:.35,roughness:.25});
  const red=material({color:0xb61928,emissive:0x8d0e1d,emissiveIntensity:.5,roughness:.23});
  const parts={},trackedMaterials=[];
  function mesh(geometry,material,parent=car,id){const node=new T.Mesh(geometry,material);parent.add(node);if(id)node.userData.part=id;return node;}
  function box(w,h,d,x,y,z,mat,parent=car,id){const m=mesh(new T.BoxGeometry(w,h,d),mat,parent,id);m.position.set(x,y,z);return m;}
  function line(points,material=chrome,radius=.008,parent=car){const curve=new T.CatmullRomCurve3(points.map(p=>new T.Vector3(...p)));return mesh(new T.TubeGeometry(curve,Math.max(4,points.length*3),radius,5,false),material,parent);}
  function surface(rows,mat,parent=car,id,openTop=false){
   const positions=[],indices=[],columns=rows[0].length;for(const row of rows)for(const point of row)positions.push(...point);
   for(let i=0;i<rows.length-1;i++)for(let j=0;j<columns-1;j++){if(openTop&&j>=5&&j<=8)continue;const a=i*columns+j,b=a+columns;indices.push(a,b,a+1,b,b+1,a+1);}
   const geometry=new T.BufferGeometry();geometry.setAttribute('position',new T.Float32BufferAttribute(positions,3));geometry.setIndex(indices);geometry.computeVertexNormals();return mesh(geometry,mat,parent,id);
  }
  function loft(sections,mat,parent=car,openTop=false){
   const curves=[0,1,2,3].map(k=>new T.SplineCurve(sections.map((s,i)=>new T.Vector2(i,s[k]))));
   const samples=[];for(let j=0;j<=(sections.length-1)*12;j++){const t=j/((sections.length-1)*12);samples.push(curves.map(curve=>curve.getPoint(t).y));}
   // Cut wheel openings into the body rather than painting tyres over a solid
   // slab. The narrower underbody stays inside the tyres on either side.
   const rows=samples.map(([z,w,low,top])=>{const dz=Math.min(Math.abs(z-1.49),Math.abs(z+1.5)),arch=dz<.398?.365+Math.sqrt(.398**2-dz**2):low,edge=Math.max(low,arch),shoulder=Math.max(top,edge+.035);return [[-w*.76,low,z],[-w*.95,edge,z],[-w,Math.max(edge,shoulder-.14),z],[-w,Math.max(edge,shoulder-.075),z],[-w*.985,Math.max(edge,shoulder-.025),z],[-w*.91,shoulder,z],[-w*.55,shoulder+.018,z],[0,shoulder+.025,z],[w*.55,shoulder+.018,z],[w*.91,shoulder,z],[w*.985,Math.max(edge,shoulder-.025),z],[w,Math.max(edge,shoulder-.075),z],[w,Math.max(edge,shoulder-.14),z],[w*.95,edge,z],[w*.76,low,z],[-w*.76,low,z]];});
   const obj=surface(rows,mat,parent,undefined,openTop);obj.material.side=T.DoubleSide;return obj;
  }
  function panel(points,mat,parent=car,id){
   // Polygon on a side of the car, with a subtle compound surface.
   const shape=new T.Shape(points.map(p=>new T.Vector2(p[2],p[1]))),geometry=new T.ShapeGeometry(shape,8),a=geometry.attributes.position;
   for(let i=0;i<a.count;i++){const z=a.getX(i),y=a.getY(i);let x=points[0][0];if(Math.abs(x)>.6)x=Math.sign(x)*(.915-(Math.max(0,y-1.02))*.43);a.setXYZ(i,x,y,z);}geometry.computeVertexNormals();
   const m=mesh(geometry,mat,parent,id);mat.side=T.DoubleSide;return m;
  }
  // Lower chassis and smoothly contoured front/rear body, separate from doors.
  loft([[-2.44,.71,.38,.62],[-2.3,.88,.34,.67],[-1.65,.92,.34,.66],[0,.93,.34,.66],[1.6,.91,.34,.66],[2.33,.84,.36,.65],[2.46,.69,.43,.64]],paint);
  loft([[1.04,.92,.62,.95],[1.42,.94,.62,.93],[1.93,.9,.57,.89],[2.34,.82,.46,.76],[2.46,.7,.45,.68]],paint,car,true);
  loft([[-2.45,.71,.43,.72],[-2.28,.87,.55,.91],[-1.75,.94,.6,1.0],[-1.12,.92,.63,1.02]],paint,car,true);
  box(1.45,.08,1.12,0,.72,1.62,black);box(.76,.15,.66,0,.81,1.57,interior);
  for(let i=0;i<4;i++)box(.5,.018,.035,0,.892,1.4+i*.1,chrome);
  box(1.4,.08,.75,0,.68,-1.94,interior);box(1.3,.06,.2,0,.99,-1.54,paint);
  box(1.66,.08,3.3,0,.46,0,black);box(1.5,.06,2.1,0,.65,-.05,interior);
  // Fixed passenger cell: roof, windscreens and slim pillars.
  const roofRows=[];
  for(const [z,w,y]of [[-.99,.67,1.43],[-.86,.72,1.48],[-.55,.74,1.50],[0,.73,1.49],[.28,.68,1.44]]){const row=[];for(let j=0;j<=10;j++){const x=(j/5-1)*w;row.push([x,y+.04*(1-(x/w)**2),z]);}roofRows.push(row);}surface(roofRows,paint);
  surface([[[-.68,1.44,.29],[.68,1.44,.29]],[[-.84,1.015,1.05],[.84,1.015,1.05]]],glass);
  surface([[[-.67,1.43,-1.0],[.67,1.43,-1.0]],[[-.84,1.03,-1.63],[.84,1.03,-1.63]]],glass);
  for(const s of [-1,1]){
   line([[s*.84,1.03,1.06],[s*.68,1.44,.28],[s*.71,1.49,-.6],[s*.67,1.43,-1.0],[s*.84,1.03,-1.65]],chrome,.012);
   line([[s*.86,.98,1.07],[s*.91,.98,-1.25],[s*.85,1.02,-1.64]],chrome,.009);
   box(.045,.45,.067,s*.77,1.22,-.18,black);
   box(.055,.09,2.57,s*.92,.44,-.13,chrome);
  }
  // Four separately hinged doors with sliding glass; body-colored inner panels.
  for(const side of [-1,1])for(const front of [true,false]){
   const id=(front?'front':'rear')+(side<0?'Left':'Right')+'Door',windowId=id.replace('Door','Window'),hingeZ=front?1.055:-.19,endZ=front?-.17:-1.16;
   const group=new T.Group();group.position.set(side*.9,.0,hingeZ);car.add(group);
   const panelMat=paint.clone(),glassMat=glass.clone();trackedMaterials.push(panelMat,glassMat);
   const worldPoints=front?[[side*.915,.49,1.03],[side*.915,1.015,1.03],[side*.915,1.015,-.16],[side*.915,.49,-.16]]:[[side*.915,.49,-.2],[side*.915,1.015,-.2],[side*.915,1.015,-1.15],[side*.915,.78,-1.26],[side*.915,.49,-.98]];
   const door=panel(worldPoints,panelMat,car,id);group.attach(door);
   const inner=box(.035,.39,front?1.12:.9,side*.87,.72,front?.45:-.66,interior,car,id);group.attach(inner);
   const windowGroup=new T.Group();group.add(windowGroup);
   const windowPoints=front?[[side*.9,1.04,1.015],[side*.9,1.415,.26],[side*.9,1.445,-.14],[side*.9,1.04,-.14]]:[[side*.9,1.04,-.22],[side*.9,1.445,-.22],[side*.9,1.42,-.96],[side*.9,1.04,-1.22]];
   const pane=panel(windowPoints,glassMat,car,windowId);windowGroup.attach(pane);
   const handle=box(.028,.035,.17,side*.935,.96,front?.02:-.94,chrome,car,id);group.attach(handle);
   const belt=line([[side*.925,1.025,hingeZ-.02],[side*.925,1.025,endZ+.02]],chrome,.009,car);group.attach(belt);
   if(front){const mirror=box(.18,.105,.23,side*1.0,1.08,.87,paint,car,id);mirror.rotation.y=side*.17;group.attach(mirror);box(.13,.07,.025,side*1.015,1.08,.735,glass,car);}
   parts[id]={group,axis:'y',amount:-side*1.05,current:0,target:0,mat:panelMat,base:paint.color.clone(),key:id};
   parts[windowId]={group:windowGroup,axis:'y',slide:true,amount:-.29,current:0,target:0,mat:glassMat,base:glass.color.clone(),key:windowId};
  }
  // Bonnet and trunk lid are independent: hinges follow physical opening axes.
  for(const [id,z,width,depth,y,angle]of [['hood',1.04,1.58,1.16,.966,-.73],['trunk',-1.65,1.57,.62,1.024,.92]]){
   const group=new T.Group();group.position.set(0,y,z);car.add(group);const mat=paint.clone();trackedMaterials.push(mat);
   const rows=[];for(let i=0;i<=8;i++){const t=i/8,z=(id==='hood'?1:-1)*depth*t,w=width/2*(1-.07*t);const row=[];for(let j=0;j<=10;j++){const x=(j/5-1)*w;row.push([x,.022*(1-(x/w)**2)-(id==='hood'?.085:.04)*t,z]);}rows.push(row);}const lid=surface(rows,mat,group,id);lid.material.side=T.DoubleSide;
   parts[id]={group,axis:'x',amount:angle,current:0,target:0,mat,base:paint.color.clone(),key:id};
  }
  // Panoramic sunroof represents the reported sunroof field, not trim equipment.
  const sunGroup=new T.Group();sunGroup.position.set(0,1.539,-.33);car.add(sunGroup);const sunMat=glass.clone();trackedMaterials.push(sunMat);
  box(1.12,.018,.75,0,0,0,sunMat,sunGroup,'0x030105000B');parts['0x030105000B']={group:sunGroup,axis:'z',slide:true,amount:-.38,current:0,target:0,mat:sunMat,base:glass.color.clone()};
  // A restrained interior remains visible when the doors open.
  for(const x of [-.42,.42])for(const z of [.24,-.72]){box(.5,.13,.51,x,.66,z,interior);const back=box(.5,.48,.13,x,.93,z-.22,interior);back.rotation.x=-.12;box(.24,.18,.1,x,1.23,z-.24,interior);}
  box(1.5,.18,.3,0,.95,.88,interior);box(.22,.24,1.2,0,.8,.05,black);
  const wheel=mesh(new T.TorusGeometry(.16,.018,6,24),black);wheel.position.set(-.43,1.07,.72);wheel.rotation.x=-.7;
  const screen=box(.39,.2,.025,0,1.08,.71,black);box(.32,.135,.008,0,1.09,.692,new T.MeshBasicMaterial({color:0x546b83}));screen.rotation.x=-.2;
  // Tyres, multi-spoke alloy wheels, arches and lower trim.
  for(const x of [-.94,.94])for(const z of [-1.5,1.49]){
   const group=new T.Group();group.position.set(x,.365,z);car.add(group);
   const tyre=mesh(new T.TorusGeometry(.273,.093,10,40),rubber,group);tyre.rotation.y=Math.PI/2;
   const disc=mesh(new T.CylinderGeometry(.235,.235,.055,32),chrome,group);disc.rotation.z=Math.PI/2;
   const face=x>0?.074:-.074;const brake=mesh(new T.CylinderGeometry(.19,.19,.008,24),black,group);brake.rotation.z=Math.PI/2;brake.position.x=face;
   for(let j=0;j<10;j++){const a=j*Math.PI/5,spoke=box(.014,.035,.18,face*1.1,Math.sin(a)*.12,Math.cos(a)*.12,chrome,group);spoke.rotation.x=-a;}
   const hub=mesh(new T.CylinderGeometry(.06,.06,.025,20),chrome,group);hub.rotation.z=Math.PI/2;hub.position.x=face*1.2;
   const arch=[];for(let j=0;j<=20;j++){const a=j*Math.PI/20;arch.push([Math.sign(x)*.942,.365+Math.sin(a)*.393,z+Math.cos(a)*.393]);}line(arch,black,.017);
  }
  // Wide grille and slender lighting signature reference the existing sedan photo.
  box(1.23,.18,.026,0,.645,2.445,black);
  for(let j=0;j<3;j++)box(1.26,.007,.031,0,.59+j*.055,2.465,chrome);
  box(1.15,.10,.025,0,.445,2.39,black);box(.43,.11,.008,0,.535,2.468,black);
  for(const s of [-1,1]){
   const head=box(.43,.05,.055,s*.57,.80,2.255,black);head.rotation.y=s*.26;
   line([[s*.85,.805,2.17],[s*.67,.817,2.30],[s*.32,.821,2.36]],white,.009);
   const tail=box(.49,.07,.065,s*.57,.88,-2.3,red);tail.rotation.y=-s*.1;
   line([[s*.86,.89,-2.18],[s*.66,.91,-2.32],[s*.28,.91,-2.35]],red,.014);
   box(.35,.035,.04,s*.6,.43,-2.37,chrome);
  }
  // Soft procedural ground shadow is a texture for lighting, not a source image.
  const shadowCanvas=document.createElement('canvas');shadowCanvas.width=128;shadowCanvas.height=128;const ctx=shadowCanvas.getContext('2d'),gradient=ctx.createRadialGradient(64,64,10,64,64,62);gradient.addColorStop(0,'rgba(18,28,44,.34)');gradient.addColorStop(1,'rgba(18,28,44,0)');ctx.fillStyle=gradient;ctx.fillRect(0,0,128,128);
  const shadowTexture=new T.CanvasTexture(shadowCanvas),shadow=mesh(new T.PlaneGeometry(3.6,6.4),new T.MeshBasicMaterial({map:shadowTexture,transparent:true,depthWrite:false}));shadow.rotation.x=-Math.PI/2;shadow.position.y=.015;
  // Batch the static body/interior/wheels by shared material to keep draw calls
  // low. Moving and hit-test meshes retain their independent transforms.
  for(const part of Object.values(parts))part.group.userData.movable=true;
  car.updateMatrixWorld(true);const batches=new Map();
  car.traverse(node=>{if(!node.isMesh||node===shadow||node.userData.part)return;let ancestor=node.parent;while(ancestor&&ancestor!==car){if(ancestor.userData.movable)return;ancestor=ancestor.parent;}if(!batches.has(node.material))batches.set(node.material,[]);batches.get(node.material).push(node);});
  for(const [material,nodes]of batches){if(nodes.length<2)continue;const pos=[],norm=[];for(const node of nodes){const geometry=node.geometry.index?node.geometry.toNonIndexed():node.geometry.clone();geometry.applyMatrix4(node.matrixWorld);pos.push(...geometry.attributes.position.array);norm.push(...geometry.attributes.normal.array);geometry.dispose();node.removeFromParent();node.geometry.dispose();}const geometry=new T.BufferGeometry();geometry.setAttribute('position',new T.Float32BufferAttribute(pos,3));geometry.setAttribute('normal',new T.Float32BufferAttribute(norm,3));mesh(geometry,material);}
  let mounted=host,visible=false,intersecting=true,lost=false,dark=false,reduced=false,selected=null,partsState={},frame=0,draws=0,last=0,wakeUntil=0;
  let yaw=-.62,pitch=.28,distance=7.8,yawVelocity=0,pitchVelocity=0,pointer=null,moved=false,pinch=null;
  const touches=new Map();
  const raycaster=new T.Raycaster(),pointerNdc=new T.Vector2();
  function cameraPosition(){const d=distance;camera.position.set(Math.sin(yaw)*Math.cos(pitch)*d,target.y+Math.sin(pitch)*d,Math.cos(yaw)*Math.cos(pitch)*d);camera.lookAt(target);}
  function resize(){const r=mounted.getBoundingClientRect();if(!r.width||!r.height)return;renderer.setSize(r.width,r.height,false);camera.aspect=r.width/r.height;camera.updateProjectionMatrix();distance=Math.min(10,Math.max(5.4,4.6/Math.min(camera.aspect,1.3)));cameraPosition();invalidate();}
  function tick(time){
   frame=0;if(!visible||!intersecting||document.hidden||lost)return;
   const dt=Math.min(.25,last?(time-last)/1000:.016);last=time;let moving=false;
   if(!pointer&&Math.abs(yawVelocity)+Math.abs(pitchVelocity)>.001&&!reduced){yaw+=yawVelocity;pitch=T.MathUtils.clamp(pitch+pitchVelocity,.12,1.12);yawVelocity*=Math.exp(-10*dt);pitchVelocity*=Math.exp(-10*dt);moving=true;}
   for(const part of Object.values(parts)){
    const next=reduced?part.target:part.current+(part.target-part.current)*(1-Math.exp(-9*dt));
    if(Math.abs(next-part.current)>.0002){part.current=next;moving=true;}else part.current=part.target;
    if(part.slide){const key=part.axis;part.group.position[key]=part.current*part.amount+(part.group.userData.basePosition?.[key]||0);}else part.group.rotation[part.axis]=part.current*part.amount;
   }
   cameraPosition();renderer.render(scene,camera);draws++;
   if(moving||time<wakeUntil)frame=requestAnimationFrame(tick);
  }
  function invalidate(){if(visible&&intersecting&&!document.hidden&&!lost&&!frame)frame=requestAnimationFrame(tick);}
  function mount(next,enabled=true){if(!next)return;mounted=next;mounted.append(canvas);visible=enabled;intersecting=true;resize();}
  function setVisible(value){visible=!!value;if(!visible){cancelAnimationFrame(frame);frame=0;pointer=null;touches.clear();pinch=null;yawVelocity=pitchVelocity=0;canvas.dataset.dragging='false';}else{last=0;resize();}}
  function update(state,{selection=null,isDark=false,reduceMotion=false}={}){
   partsState=state||{};selected=selection;dark=isDark;reduced=reduceMotion;
   for(const [id,part]of Object.entries(parts)){
    const record=partsState[id];part.target=record?.active===true?1:0;
    part.mat.color.copy(part.base);part.mat.emissive?.setHex(0x000000);
    if(record?.active===true)part.mat.emissive?.setHex(id.indexOf('Window')>=0?0x1a7fd4:0xb8621a);
    if(id===selected){part.mat.emissive?.setHex(0x123c6b);part.mat.emissiveIntensity=.38;}else part.mat.emissiveIntensity=record?.active===true?.45:.32;
    // Unknown remains neutral. A neutral closed pose never establishes a state.
    if(record?.active===null)part.mat.color.lerp(new T.Color(0x89929b),.12);
   }
   renderer.toneMappingExposure=dark?1.15:1.15;invalidate();
  }
  for(const part of Object.values(parts))if(part.slide)part.group.userData.basePosition=part.group.position.clone();
  canvas.addEventListener('pointerdown',e=>{if(!visible)return;touches.set(e.pointerId,{x:e.clientX,y:e.clientY});canvas.setPointerCapture(e.pointerId);canvas.dataset.dragging='true';yawVelocity=pitchVelocity=0;if(touches.size===2){const [a,b]=[...touches.values()];pinch={span:Math.hypot(a.x-b.x,a.y-b.y),distance};pointer=null;moved=true;return;}pointer={id:e.pointerId,x:e.clientX,y:e.clientY,startX:e.clientX,startY:e.clientY,time:performance.now()};moved=false;});
  canvas.addEventListener('pointermove',e=>{if(touches.has(e.pointerId))touches.set(e.pointerId,{x:e.clientX,y:e.clientY});if(pinch&&touches.size>=2){const [a,b]=[...touches.values()],span=Math.hypot(a.x-b.x,a.y-b.y);distance=T.MathUtils.clamp(pinch.distance*pinch.span/Math.max(20,span),5.5,12);invalidate();return;}if(!pointer||pointer.id!==e.pointerId)return;const dx=e.clientX-pointer.x,dy=e.clientY-pointer.y;if(Math.hypot(e.clientX-pointer.startX,e.clientY-pointer.startY)>7)moved=true;if(moved){yawVelocity=-dx*.009;pitchVelocity=dy*.006;yaw+=yawVelocity;pitch=T.MathUtils.clamp(pitch+pitchVelocity,.12,1.12);pointer.x=e.clientX;pointer.y=e.clientY;invalidate();}});
  const release=e=>{touches.delete(e.pointerId);if(pinch){if(!touches.size){pinch=null;canvas.dataset.dragging='false';}return;}if(!pointer||pointer.id!==e.pointerId)return;const wasMoved=moved;pointer=null;canvas.dataset.dragging='false';try{canvas.releasePointerCapture(e.pointerId);}catch(ignored){}if(!wasMoved&&e.type!=='pointercancel'){const r=canvas.getBoundingClientRect();pointerNdc.set((e.clientX-r.left)/r.width*2-1,-(e.clientY-r.top)/r.height*2+1);raycaster.setFromCamera(pointerNdc,camera);const hit=raycaster.intersectObjects(car.children,true)[0];if(hit?.object.userData.part)onPart?.(hit.object.userData.part);}invalidate();};canvas.addEventListener('pointerup',release);canvas.addEventListener('pointercancel',release);
  canvas.addEventListener('keydown',e=>{if(['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','+','-','Home'].includes(e.key)){e.preventDefault();if(e.key==='ArrowLeft')yaw-=.18;if(e.key==='ArrowRight')yaw+=.18;if(e.key==='ArrowUp')pitch=Math.min(1.12,pitch+.1);if(e.key==='ArrowDown')pitch=Math.max(.12,pitch-.1);if(e.key==='+')distance=Math.max(5.5,distance-.5);if(e.key==='-')distance=Math.min(12,distance+.5);if(e.key==='Home')reset();invalidate();}});
  canvas.addEventListener('webglcontextlost',e=>{e.preventDefault();lost=true;cancelAnimationFrame(frame);frame=0;onFailure?.();});
  canvas.addEventListener('webglcontextrestored',()=>{lost=false;resize();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden){cancelAnimationFrame(frame);frame=0;pointer=null;touches.clear();pinch=null;yawVelocity=pitchVelocity=0;canvas.dataset.dragging='false';}else{last=0;invalidate();}});
  const observer=new IntersectionObserver(entries=>{for(const entry of entries)if(entry.target===mounted){intersecting=entry.isIntersecting;if(intersecting)invalidate();else{cancelAnimationFrame(frame);frame=0;}}});
  const resizeObserver=new ResizeObserver(()=>resize());
  function reset(){yaw=-.62;pitch=.28;yawVelocity=pitchVelocity=0;resize();}
  function view(name){yaw=({front:0,rear:Math.PI,left:-Math.PI/2,right:Math.PI/2,hero:1.27})[name]??-.62;pitch=name==='top'?1.12:(name==='hero'?.26:.28);yawVelocity=pitchVelocity=0;invalidate();}
  function observe(next){observer.disconnect();resizeObserver.disconnect();observer.observe(next);resizeObserver.observe(next);}
  const originalMount=mount;mount=(next,enabled=true)=>{originalMount(next,enabled);observe(next);};mount(host);
  return Object.freeze({mount,setVisible,update,reset,view,zoom:delta=>{distance=T.MathUtils.clamp(distance+delta,5.5,12);invalidate();},diagnostics:()=>({tier:software?'software':'standard',draws,scheduled:!!frame,visible,intersecting,lost,meshes:renderer.info.render.calls,triangles:renderer.info.render.triangles,geometries:renderer.info.memory.geometries,textures:renderer.info.memory.textures,yaw,pitch,distance,parts:Object.fromEntries(Object.entries(parts).map(([id,p])=>[id,{target:p.target,current:p.current}]))})});
 }
 root.VehicleScene=Object.freeze({create});
})(typeof globalThis!=='undefined'?globalThis:this);
