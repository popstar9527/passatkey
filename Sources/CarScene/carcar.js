/* PassatKey 3D 车模（帕萨特 2026 · 380TSI 龙腾，PassatLongtengOrbit.glb）
 *
 * 模型结构（101 节点 / 87 mesh / 26 材质 / 13 贴图 / 无预置动画）：
 *   joint_frontLeft / joint_frontRight / joint_rearLeft / joint_rearRight —— 四门铰链，绕 Y
 *   joint_tailgate —— 尾门铰链，绕 X
 *   window_frontLeft / window_frontRight / window_rearLeft / window_rearRight —— 窗玻璃挂点，
 *       挂在各自门铰链下面，降窗只要改它的 position.y，开门时自动跟门转
 *
 * 坐标系：车头 +Z、车左 +X（主驾在 +X 侧）、车顶 +Y，单位米，车长 4.95。
 * 相机走球坐标绕车转，az 增大是从车左侧往车头方向绕：
 *   az = 0    → 相机在 +X（车左正侧），车头落在屏幕左侧
 *   az = π/2  → 相机在 +Z（车头正前）
 * 这样主驾侧始终朝向观察者，和实车看车的位置一致。
 *
 * 车内视角：车身外板和玻璃都是 doubleSided 的，从座舱里看背面会被渲染成黑壳，
 * 所以把 carpaint / glass 强制改回 FrontSide —— 背面被剔除，坐在车里就能直接
 * 透过前风挡看到外面，不用 hide 任何 mesh。空调一开就把相机推到主驾眼位。
 */
(function () {
  var V = window.VehicleScene = {};
  var BUILD = "32";   // 换模型时把版本号抬一下，别让 WebView 拿去缓存的旧 glb

  var DOOR_ANGLE = Math.PI * 0.25;   // 前门 45°
  var REAR_ANGLE = Math.PI * 0.22;
  var TAIL_ANGLE = Math.PI * 0.30;
  var WIN_DROP = 0.34;               // 玻璃下沉量（米）
  var LERP = 0.18;
  var CAM_LERP = 0.14;

  var TGT = { x: 0, y: 1.12, z: 0 };
  var HOME = { az: 0.40, el: 0.72, dist: 8.9 };

  // 主驾眼位（模型坐标）：x 偏左一点点，y 在坐姿头顶，z 落在前排座椅中间偏后
  var EYE = { x: 0.320, y: 1.185, z: 0.46 };
  var EYE_LOOK = { x: 0.030, y: 0.930, z: 2.05 };
  var FOV_OUT = 31, FOV_IN = 64;

  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }

  V.create = function (opts) {
    opts = opts || {};
    var host = opts.host || document.body;
    var onFail = opts.onFailure || function () {};

    var renderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    } catch (e) {
      onFail();
      return null;
    }
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setClearColor(0x000000, 0);
    if ("outputEncoding" in renderer) renderer.outputEncoding = THREE.sRGBEncoding;
    if ("toneMapping" in renderer) {
      renderer.toneMapping = THREE.ACESFilmicToneMapping;
      renderer.toneMappingExposure = 1.04;
    }
    host.appendChild(renderer.domElement);

    var scene = new THREE.Scene();
    var camera = new THREE.PerspectiveCamera(FOV_OUT, 1, 0.05, 140);

    scene.add(new THREE.HemisphereLight(0xdce8ff, 0x10151c, 0.55));
    var key = new THREE.DirectionalLight(0xffffff, 1.95);
    key.position.set(4.5, 9, 6.5);
    scene.add(key);
    var fill = new THREE.DirectionalLight(0x90b4ff, 0.9);
    fill.position.set(-7, 4.5, -4.5);
    scene.add(fill);
    var rim = new THREE.DirectionalLight(0xffffff, 1.0);
    rim.position.set(-1, 4, -9);
    scene.add(rim);
    // 座舱补光：进车内视角时座舱本身没光，全靠这盏提着，外部视角下它也顺带提亮内饰
    var cabin = new THREE.PointLight(0xbfd4ff, 0.0, 7, 2);
    cabin.position.set(0.15, 1.55, 0.25);
    scene.add(cabin);
    var cabinKey = new THREE.DirectionalLight(0xffffff, 0.0);
    cabinKey.position.set(2.6, 5.5, 1.8);
    scene.add(cabinKey);

    // 金属黑漆没有环境反射就是一团死黑，现烘一张盒子房间的环境贴图
    (function buildEnv() {
      try {
        var pm = new THREE.PMREMGenerator(renderer);
        var room = new THREE.Scene();
        room.add(new THREE.Mesh(
          new THREE.BoxGeometry(44, 26, 44),
          new THREE.MeshBasicMaterial({ color: 0x161c26, side: THREE.BackSide })
        ));
        var top = new THREE.Mesh(
          new THREE.PlaneGeometry(30, 30),
          new THREE.MeshBasicMaterial({ color: 0x9fb8e8 })
        );
        top.position.set(0, 12.4, 0);
        top.rotation.x = Math.PI / 2;
        room.add(top);
        var side = new THREE.Mesh(
          new THREE.PlaneGeometry(26, 12),
          new THREE.MeshBasicMaterial({ color: 0x7c8aa6 })
        );
        side.position.set(0, 3, -21.6);
        room.add(side);
        var side2 = new THREE.Mesh(
          new THREE.PlaneGeometry(20, 9),
          new THREE.MeshBasicMaterial({ color: 0x3d4a60 })
        );
        side2.position.set(-21.6, 3, 0);
        side2.rotation.y = Math.PI / 2;
        room.add(side2);
        scene.environment = pm.fromScene(room, 0.035).texture;
        pm.dispose();
      } catch (e) {}
    })();

    var root = new THREE.Group();
    scene.add(root);

    var parts = {};
    var glass = [];
    var shellMats = [];
    var shellMeshes = [];  // 车漆 + 玻璃的 mesh：进车内时淡出，露出座舱
    var ready = false;
    var pending = {};
    var raf = null;

    // ---------- 相机状态 ----------
    var ext = { az: HOME.az, el: HOME.el, dist: HOME.dist };   // 目标值
    var cur = { az: HOME.az, el: HOME.el, dist: HOME.dist };   // 当前值
    var vel = { az: 0, el: 0 };                                // 惯性
    var mixTarget = 0, mixNow = 0;                             // 0 外部 / 1 车内
    var dragging = false, lastX = 0, lastY = 0;

    function extPos(out) {
      var ce = Math.cos(cur.el), se = Math.sin(cur.el);
      out.set(TGT.x + cur.dist * ce * Math.cos(cur.az),
              TGT.y + cur.dist * se,
              TGT.z + cur.dist * ce * Math.sin(cur.az));
      return out;
    }

    var vTmp = new THREE.Vector3(), vLook = new THREE.Vector3();

    function poseCamera() {
      extPos(vTmp);
      var t = mixNow;
      camera.position.set(
        vTmp.x + (EYE.x - vTmp.x) * t,
        vTmp.y + (EYE.y - vTmp.y) * t,
        vTmp.z + (EYE.z - vTmp.z) * t
      );
      vLook.set(
        TGT.x + (EYE_LOOK.x - TGT.x) * t,
        TGT.y + (EYE_LOOK.y - TGT.y) * t,
        TGT.z + (EYE_LOOK.z - TGT.z) * t
      );
      camera.lookAt(vLook);
      var fov = FOV_OUT + (FOV_IN - FOV_OUT) * t;
      if (Math.abs(camera.fov - fov) > 0.01) {
        camera.fov = fov;
        camera.updateProjectionMatrix();
      }
      if (cabin) cabin.intensity = 2.6 * t;
    }

    function resize() {
      var w = host.clientWidth || window.innerWidth;
      var h = host.clientHeight || window.innerHeight;
      if (!w || !h) return;
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      kick();
    }

    function kick() {
      needsRender = true;
      if (raf !== null) return;
      raf = requestAnimationFrame(loop);
    }

    var needsRender = true;

    function loop() {
      raf = null;
      var moving = false;

      // 相机过渡
      if (!dragging && (Math.abs(vel.az) > 1e-5 || Math.abs(vel.el) > 1e-5)) {
        ext.az += vel.az;
        ext.el = clamp(ext.el + vel.el, 0.10, 1.30);
        vel.az *= 0.90;
        vel.el *= 0.90;
        moving = true;
      }
      var dAz = ext.az - cur.az, dEl = ext.el - cur.el, dD = ext.dist - cur.dist;
      if (Math.abs(dAz) > 1e-4 || Math.abs(dEl) > 1e-4 || Math.abs(dD) > 1e-3) {
        cur.az += dAz * CAM_LERP;
        cur.el += dEl * CAM_LERP;
        cur.dist += dD * CAM_LERP;
        moving = true;
      }
      var dMix = mixTarget - mixNow;
      if (Math.abs(dMix) > 0.002) {
        mixNow += dMix * 0.13;
        moving = true;
      } else if (mixNow !== mixTarget) {
        mixNow = mixTarget;
        moving = true;
      }

      // 关节动画
      Object.keys(SLOTS).forEach(function (key) {
        var slot = SLOTS[key];
        var p = parts[slot.joint];
        if (!p) return;
        var target = p.base[slot.axis] + (active(key) ? slot.amount : 0);
        var c = p.node.rotation[slot.axis];
        var next = c + (target - c) * LERP;
        if (Math.abs(target - next) < 0.0015) next = target;
        else moving = true;
        p.node.rotation[slot.axis] = next;
      });

      glass.forEach(function (g) {
        var target = g.baseY - (active(g.key) ? WIN_DROP : 0);
        var c = g.node.position.y;
        var next = c + (target - c) * LERP;
        if (Math.abs(target - next) < 0.0015) next = target;
        else moving = true;
        g.node.position.y = next;
      });

      if (shellMats.length) {
        var shellO = Math.max(0, 1 - mixNow * 1.6);
        for (var si = 0; si < shellMats.length; si++) {
          var sm = shellMats[si];
          if (Math.abs(sm.opacity - shellO) > 0.008) sm.opacity = shellO;
          sm.depthWrite = shellO > 0.7;
        }
        var hideShell = mixNow > 0.93;
        for (var mi = 0; mi < shellMeshes.length; mi++) {
          shellMeshes[mi].visible = !hideShell;
        }
      }
      if (cabinKey) cabinKey.intensity = 1.7 * mixNow;

      if (moving || needsRender) {
        needsRender = false;
        poseCamera();
        renderer.render(scene, camera);
        raf = requestAnimationFrame(loop);
      }
    }

    // ---------- 拖动旋转 ----------
    var el3 = renderer.domElement;
    el3.style.touchAction = "none";

    function onDown(e) {
      if (mixTarget > 0.5) return;     // 车内视角不转车
      dragging = true;
      moved = false;
      vel.az = 0; vel.el = 0;
      lastX = e.clientX; lastY = e.clientY;
      el3.setPointerCapture && el3.setPointerCapture(e.pointerId);
      kick();
    }

    var moved = false;

    function onMove(e) {
      if (!dragging) return;
      var dx = e.clientX - lastX, dy = e.clientY - lastY;
      lastX = e.clientX; lastY = e.clientY;
      if (Math.abs(dx) + Math.abs(dy) > 1) moved = true;
      // 手指往右拖 → 车头往屏幕右转
      ext.az = ext.az + dx * 0.0075;
      ext.el = clamp(ext.el + dy * 0.0055, 0.10, 1.42);
      vel.az = dx * 0.0035;
      vel.el = dy * 0.0026;
      kick();
    }

    function onUp(e) {
      if (!dragging) return;
      dragging = false;
      try { el3.releasePointerCapture && el3.releasePointerCapture(e.pointerId); } catch (err) {}
      kick();
    }

    // iOS 上光靠 pointer 事件拦不住 WebView 的滚动，touchmove 必须显式 preventDefault
    el3.addEventListener("touchstart", function (e) {
      if (e.touches && e.touches.length === 1) e.preventDefault();
    }, { passive: false });
    el3.addEventListener("touchmove", function (e) {
      if (e.touches && e.touches.length === 1) e.preventDefault();
    }, { passive: false });

    el3.addEventListener("pointerdown", onDown);
    el3.addEventListener("pointermove", onMove);
    el3.addEventListener("pointerup", onUp);
    el3.addEventListener("pointercancel", onUp);
    // 双指缩放不接管，避免和首页滚动打架

    function active(key) {
      var s = pending[key];
      return !!(s && s.active);
    }

    // ---------- 关节与玻璃映射 ----------
    var SLOTS = {
      frontLeftDoor:  { joint: "joint_frontLeft",  axis: "y", amount: -DOOR_ANGLE },
      frontRightDoor: { joint: "joint_frontRight", axis: "y", amount:  DOOR_ANGLE },
      rearLeftDoor:   { joint: "joint_rearLeft",   axis: "y", amount: -REAR_ANGLE },
      rearRightDoor:  { joint: "joint_rearRight",  axis: "y", amount:  REAR_ANGLE },
      trunk:          { joint: "joint_tailgate",   axis: "x", amount:  TAIL_ANGLE }
    };

    // 新模型是 window_* 挂点；老 B8 是散着的玻璃 mesh，两边都认
    var WINDOW_NODE = {
      frontLeftWindow:  "window_frontLeft",
      frontRightWindow: "window_frontRight",
      rearLeftWindow:   "window_rearLeft",
      rearRightWindow:  "window_rearRight"
    };
    var GLASS_MESH = {
      frontLeftWindow:  ["Mesh_182", "Mesh_185"],
      frontRightWindow: ["Mesh_186", "Mesh_187"],
      rearLeftWindow:   ["Mesh_176"],
      rearRightWindow:  ["Mesh_179"]
    };

    // ---------- 载入 ----------
    var loader = new THREE.GLTFLoader();
    loader.load("car.glb?b=" + BUILD, function (gltf) {
      var m = gltf.scene;

      m.traverse(function (o) {
        if (!o.isMesh) return;
        // 尾灯中间那条贯穿灯带原本是亮银镀铬饰条（网格_057 / 网格_058），
        // 按几何位置认（z 落在 -2.32 ~ -2.45 的 bright_trim），换成后尾灯同款红色玻璃。
        if (o.material && String(o.material.name || "") === "svwpassat26_bright_trim" && o.geometry) {
          o.geometry.computeBoundingBox();
          var bbz = o.geometry.boundingBox;
          if (bbz && bbz.min.z < -2.28 && bbz.max.z < -2.10) {
            var tailMat = new THREE.MeshPhysicalMaterial({
              color: 0x9c1219,
              metalness: 0.10,
              roughness: 0.06,
              transparent: true,
              opacity: 0.90,
              side: THREE.FrontSide
            });
            tailMat.emissive = new THREE.Color(0x3a050b);
            tailMat.emissiveIntensity = 1.0;
            o.material = tailMat;
            o.renderOrder = 2;
            return;
          }
        }
        var list = o.material ? (Array.isArray(o.material) ? o.material : [o.material]) : [];
        list.forEach(function (mat) {
          if (!mat) return;
          var nm = String(mat.name || "");
          if (nm === "carpaint") {
            if (mat.color) mat.color.setHex(0x07080c);
            if (mat.metalness !== undefined) mat.metalness = 0.66;
            if (mat.roughness !== undefined) mat.roughness = 0.28;
            if (mat.clearcoat !== undefined) {
              mat.clearcoat = 1.0;
              mat.clearcoatRoughness = 0.06;
            }
            if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 0.95;
            mat.side = THREE.FrontSide;
            mat.transparent = true;
            mat.opacity = 1;
            shellMats.push(mat);
            shellMeshes.push(o);
            mat.needsUpdate = true;
            return;
          }
          if (nm === "glass") {
            // 车窗 / 前后风挡 / 天窗 / 尾门玻璃：做成真透明玻璃，能看见里面
            if (mat.color) mat.color.setHex(0x0b1219);
            mat.side = THREE.FrontSide;
            if (mat.metalness !== undefined) mat.metalness = 0.0;
            if (mat.roughness !== undefined) mat.roughness = 0.06;
            if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 0.55;
            mat.transparent = true;
            mat.opacity = 0.35;
            mat.depthWrite = false;
            shellMats.push(mat);
            shellMeshes.push(o);
            mat.needsUpdate = true;
            return;
          }
          // 灯罩全家统一成透明玻璃：前大灯罩、贯穿尾灯带、前贯穿灯带用同一套参数，
          // 只是尾灯带留着暗红，不然一条灯带白一条灯罩黑，两个对不上。
          var LAMP = {
            "svwpassat26_headlamp_cover":     { c: 0x10151b, o: 0.40 },
            "svwpassat26_tail_position":      { c: 0xa8141c, o: 0.86 },
            "svwpassat26_front_position_v2":  { c: 0x1a2028, o: 0.45 }
          };
          if (LAMP[nm] !== undefined) {
            if (mat.color) mat.color.setHex(LAMP[nm].c);
            mat.transparent = true;
            mat.opacity = LAMP[nm].o;
            if (mat.metalness !== undefined) mat.metalness = 0.12;
            if (mat.roughness !== undefined) mat.roughness = 0.05;
            if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 1.9;
            if (mat.emissive) {
              mat.emissive = new THREE.Color(nm === "svwpassat26_tail_position" ? 0x3c0409 : 0x000000);
              if (mat.emissiveIntensity !== undefined) mat.emissiveIntensity = 1.0;
            }
            mat.side = THREE.FrontSide;
            mat.needsUpdate = true;
            return;
          }
          if (nm === "mirror") {
            if (mat.color) mat.color.setHex(0x1b1f26);
            if (mat.metalness !== undefined) mat.metalness = 0.5;
            if (mat.roughness !== undefined) mat.roughness = 0.38;
            mat.needsUpdate = true;
            return;
          }
          if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 0.7;
          // 外壳件统一单面：从座舱里往外看，蒙皮/饰条的背面被剔除，视线才出得去。
          // 内饰件（inner / inner_* / Interior_Texture）保持双面，不然从车里看会漏。
          if (!(nm.indexOf("inner") === 0 || nm === "Interior_Texture")) {
            mat.side = THREE.FrontSide;
          }
          mat.needsUpdate = true;
        });
      });

      var byName = {};
      m.traverse(function (o) { if (o.name) byName[o.name] = o; });

      Object.keys(SLOTS).forEach(function (key) {
        var node = byName[SLOTS[key].joint];
        if (!node) return;
        parts[SLOTS[key].joint] = {
          node: node,
          base: { x: node.rotation.x, y: node.rotation.y, z: node.rotation.z }
        };
      });

      Object.keys(WINDOW_NODE).forEach(function (key) {
        var node = byName[WINDOW_NODE[key]];
        if (node) {
          glass.push({ node: node, baseY: node.position.y, key: key });
          return;
        }
        (GLASS_MESH[key] || []).forEach(function (name) {
          var n2 = byName[name];
          if (n2) glass.push({ node: n2, baseY: n2.position.y, key: key });
        });
      });

      root.add(m);

      // 尾灯中间那条贯穿灯带：模型里没有独立网格（只在车身/贴图里），
      // 直接补一条和左右后尾灯同色同质感的红色发光薄板，位置贴住尾门中线。
      try {
        var belt = new THREE.Mesh(
          new THREE.PlaneGeometry(1.10, 0.052),
          new THREE.MeshPhysicalMaterial({
            color: 0x3c0a10, metalness: 0.0, roughness: 0.50,
            transparent: true, opacity: 0.95, side: THREE.FrontSide,
            envMapIntensity: 0.10
          })
        );
        belt.material.emissive = new THREE.Color(0x120204);
        belt.material.emissiveIntensity = 0.60;
        belt.position.set(0, 0.900, -2.436);
        belt.rotation.y = Math.PI;
        belt.name = "tailBelt";
        m.add(belt);
      } catch (e) {}

      ready = true;
      resize();
      poseCamera();
      renderer.render(scene, camera);
      kick();
    }, undefined, function (err) {
      if (window.console) console.log("glb load failed", err);
      onFail();
    });

    window.addEventListener("resize", resize);
    setTimeout(function () { resize(); poseCamera(); kick(); }, 60);

    // ---------- 对外接口 ----------
    return {
      update: function (next) {
        pending = next || {};
        // hvac 开着就把视角推进座舱
        mixTarget = (pending.hvac && pending.hvac.active) ? 1 : 0;
        kick();
      },
      view: function (name) {
        switch (name) {
          case "front": ext.az = Math.PI / 2; ext.el = 0.40; break;
          case "rear":  ext.az = -Math.PI / 2; ext.el = 0.40; break;
          case "left":  ext.az = 0; ext.el = 0.34; break;
          case "right": ext.az = Math.PI; ext.el = 0.34; break;
          case "top":   ext.az = HOME.az; ext.el = 1.42; break;
          case "cabin": mixTarget = 1; break;
          default:      ext.az = HOME.az; ext.el = HOME.el; ext.dist = HOME.dist; break;
        }
        kick();
      },
      spin: function (d) { ext.az += (d || 0.5); kick(); },
      zoom: function (d) { if (d) { ext.dist = d; kick(); } },
      aim: function (az, el) { if (az !== undefined) ext.az = az; if (el !== undefined) ext.el = el; kick(); },
      reset: function () {
        pending = {};
        mixTarget = 0;
        ext.az = HOME.az; ext.el = HOME.el; ext.dist = HOME.dist;
        vel.az = 0; vel.el = 0;
        Object.keys(parts).forEach(function (k) {
          var p = parts[k];
          p.node.rotation.set(p.base.x, p.base.y, p.base.z);
        });
        glass.forEach(function (g) { g.node.position.y = g.baseY; });
        kick();
      }
    };
  };
})();
