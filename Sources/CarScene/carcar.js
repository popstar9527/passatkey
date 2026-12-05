/* PassatKey 3D 车模：真车网格（PassatB8Orbit.glb，96 mesh / 24 贴图）
 *
 * 模型自带六个铰链关节：
 *   joint_frontLeft / joint_frontRight / joint_rearLeft / joint_rearRight
 *   joint_hood / joint_tailgate
 * 车窗玻璃是独立 mesh（材质 window_glass），挂在各自车门关节下，
 * 所以降窗只要改玻璃的局部 Y，开门时它会跟着门一起转。
 *
 * 模型坐标系：车头 +Z、车左 +X、车顶 +Y。
 * 整个模型绕 Y 转 -90°，让车头指向 -X（屏幕左）：
 *   车头 +Z  -> -X（左）
 *   车左 +X  -> +Z（相机所在的这一侧，俯视时落在屏幕下半边）
 * 这样主驾侧永远在屏幕下方，和实车一致。
 */
(function () {
  var V = window.VehicleScene = {};

  var DOOR_ANGLE = Math.PI * 0.28;   // 前门开 50°
  var REAR_ANGLE = Math.PI * 0.26;   // 后门略小
  var HOOD_ANGLE = Math.PI * 0.26;
  var TAIL_ANGLE = Math.PI * 0.34;
  var WIN_DROP = 0.40;               // 玻璃下沉量（米）
  var LERP = 0.20;

  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }

  V.create = function (opts) {
    opts = opts || {};
    var host = opts.host || document.body;
    var onFail = opts.onFailure || function () {};
    var onPart = opts.onPart || function () {};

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
      renderer.toneMappingExposure = 1.02;
    }
    host.appendChild(renderer.domElement);

    var scene = new THREE.Scene();
    var camera = new THREE.PerspectiveCamera(31, 1, 0.1, 120);

    // 三点布光：车漆是金属漆，没有环境贴图会发死，靠这几盏把高光撑起来
    scene.add(new THREE.HemisphereLight(0xdce8ff, 0x10151c, 0.72));
    var key = new THREE.DirectionalLight(0xffffff, 2.15);
    key.position.set(4.5, 9, 6.5);
    scene.add(key);
    var fill = new THREE.DirectionalLight(0x90b4ff, 0.85);
    fill.position.set(-7, 4.5, -4.5);
    scene.add(fill);
    var rim = new THREE.DirectionalLight(0xffffff, 1.15);
    rim.position.set(-1, 4, -9);
    scene.add(rim);

    // 黑车漆是金属漆，没有环境反射就是一团死黑。这里用 PMREM 从一个自建的
    // 盒子房间烘一张环境贴图：深色墙面 + 头顶冷光 + 一侧亮面，够撑出高光带了。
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
    root.rotation.y = -Math.PI / 2;
    scene.add(root);

    var parts = {};        // 关节：名字 -> { node, base:{x,y,z} }
    var glass = [];        // 玻璃：{ node, baseY, key }
    var ready = false;
    var pending = {};
    var view = "hero";
    var raf = null;
    var dirty = true;

    // ---------- 视角 ----------
    function applyView() {
      var p, t;
      switch (view) {
        case "front": p = [-8.6, 3.2, 0.2]; t = [0, 0.7, 0]; break;
        case "rear":  p = [8.6, 3.2, 0.2]; t = [0, 0.7, 0]; break;
        case "left":  p = [0.2, 5.6, 8.6]; t = [0, 0.7, 0]; break;
        case "right": p = [0.2, 5.6, -8.6]; t = [0, 0.7, 0]; break;
        case "top":   p = [0, 11.4, 0.01]; t = [0, 0, 0]; break;
        default:      p = [0, 5.95, 5.15]; t = [0, 0.86, 0]; break;
      }
      camera.position.set(p[0], p[1], p[2]);
      camera.lookAt(t[0], t[1], t[2]);
      camera.updateProjectionMatrix();
      kick();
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

    // ---------- 动画 ----------
    var SLOTS = {
      frontLeftDoor:  { joint: "joint_frontLeft",  axis: "y", amount: -DOOR_ANGLE },
      frontRightDoor: { joint: "joint_frontRight", axis: "y", amount:  DOOR_ANGLE },
      rearLeftDoor:   { joint: "joint_rearLeft",   axis: "y", amount: -REAR_ANGLE },
      rearRightDoor:  { joint: "joint_rearRight",  axis: "y", amount:  REAR_ANGLE },
      hood:           { joint: "joint_hood",       axis: "x", amount: -HOOD_ANGLE },
      trunk:          { joint: "joint_tailgate",   axis: "x", amount:  TAIL_ANGLE }
    };

    var GLASS_MAP = {
      frontLeftWindow:  ["Mesh_182", "Mesh_185"],
      frontRightWindow: ["Mesh_186", "Mesh_187"],
      rearLeftWindow:   ["Mesh_176"],
      rearRightWindow:  ["Mesh_179"]
    };

    function active(key) {
      var s = pending[key];
      return !!(s && s.active);
    }

    function kick() {
      if (raf !== null) { dirty = true; return; }
      dirty = true;
      raf = requestAnimationFrame(loop);
    }

    function loop() {
      raf = null;
      var moving = false;

      Object.keys(SLOTS).forEach(function (key) {
        var slot = SLOTS[key];
        var p = parts[slot.joint];
        if (!p) return;
        var base = p.base[slot.axis];
        var target = base + (active(key) ? slot.amount : 0);
        var cur = p.node.rotation[slot.axis];
        var next = cur + (target - cur) * LERP;
        if (Math.abs(target - next) < 0.0015) next = target;
        else moving = true;
        p.node.rotation[slot.axis] = next;
      });

      glass.forEach(function (g) {
        var target = g.baseY - (active(g.key) ? WIN_DROP : 0);
        var cur = g.node.position.y;
        var next = cur + (target - cur) * LERP;
        if (Math.abs(target - next) < 0.0015) next = target;
        else moving = true;
        g.node.position.y = next;
      });

      if ("updateMatrixWorld" in scene) scene.updateMatrixWorld();

      if (moving || dirty) {
        renderer.render(scene, camera);
        dirty = false;
        raf = requestAnimationFrame(loop);
      }
    }

    // ---------- 载入 ----------
    var loader = new THREE.GLTFLoader();
    loader.load("car.glb", function (gltf) {
      var m = gltf.scene;

      m.traverse(function (o) {
        if (!o.isMesh) return;
        var mats = o.material ? (Array.isArray(o.material) ? o.material : [o.material]) : [];
        mats.forEach(function (mat) {
          if (!mat) return;
          var nm = String(mat.name || '');
          // 车漆按第三方包那台黑车来：深炭黑金属漆，靠方向光拉出高光带
          if (nm === 'carpaint') {
            if (mat.color) mat.color.setHex(0x0a0c10);
            if (mat.metalness !== undefined) mat.metalness = 0.78;
            if (mat.roughness !== undefined) mat.roughness = 0.34;
            if (mat.clearcoat !== undefined) {
              mat.clearcoat = 1.0;
              mat.clearcoatRoughness = 0.08;
            }
            if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 1.1;
            mat.needsUpdate = true;
            return;
          }
          // 后视镜壳跟车漆一起变黑，不然黑车上挂两个白耳朵
          if (nm === 'VW_MI_Mirror_004') {
            if (mat.color) mat.color.setHex(0x1b1f26);
            if (mat.metalness !== undefined) mat.metalness = 0.45;
            if (mat.roughness !== undefined) mat.roughness = 0.42;
            mat.needsUpdate = true;
            return;
          }
          // 没有环境贴图时金属度太高会整块发黑，压到 0.4 左右靠方向光出高光
          if (mat.metalness !== undefined && mat.metalness > 0.45) mat.metalness = 0.4;
          if (mat.roughness !== undefined && mat.roughness > 0.92) mat.roughness = 0.86;
          if (mat.envMapIntensity !== undefined) mat.envMapIntensity = 0.55;
          mat.needsUpdate = true;
        });
      });

      var byName = {};
      m.traverse(function (o) {
        if (o.name) byName[o.name] = o;
      });

      Object.keys(SLOTS).forEach(function (key) {
        var node = byName[SLOTS[key].joint];
        if (!node) return;
        parts[SLOTS[key].joint] = {
          node: node,
          base: { x: node.rotation.x, y: node.rotation.y, z: node.rotation.z }
        };
      });

      Object.keys(GLASS_MAP).forEach(function (key) {
        GLASS_MAP[key].forEach(function (name) {
          var node = byName[name];
          if (!node) return;
          glass.push({ node: node, baseY: node.position.y, key: key });
        });
      });

      root.add(m);
      ready = true;
      resize();
      applyView();
      kick();
    }, undefined, function (err) {
      if (window.console) console.log("glb load failed", err);
      onFail();
    });

    window.addEventListener("resize", resize);
    setTimeout(function () {
      resize();
      applyView();
    }, 60);

    // ---------- 对外接口 ----------
    return {
      update: function (next) {
        pending = next || {};
        kick();
      },
      view: function (name) {
        view = name || "hero";
        applyView();
      },
      reset: function () {
        pending = {};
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
