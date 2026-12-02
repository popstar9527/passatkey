(function (root, factory) {
  'use strict';
  const data = factory();
  if (typeof module === 'object' && module.exports) module.exports = data;
  if (root) root.VehicleData = data;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  // Code names and state text come from the retained 74-field VSR response.
  // Door closure and five window positions were verified by single-field
  // mutations through the actual Chinese 5.2.0 SDK transformer (2026-11-04).
  // Numeric state enums are deliberately not decoded from values such as 2/3.
  const definitions = Object.create(null);
  function define(code, name, category, options) {
    definitions[code.toUpperCase()] = Object.freeze(Object.assign({
      name, category, kind: 'measurement', positionVerified: true
    }, options || {}));
  }
  define('0x0101010001', '接口回显标记', 'other', {kind: 'metadata'});
  define('0x0101010002', '总里程', 'other');
  define('0x0203010001', '距换油保养里程', 'other', {signedInterval: true});
  define('0x0203010002', '距换油保养时间（原始值）', 'other', {signedInterval: true});
  define('0x0203010003', '距检查保养里程', 'other', {signedInterval: true});
  define('0x0203010004', '距检查保养时间（原始值）', 'other', {signedInterval: true});
  define('0x020203A222', '车辆提示 A222（正文未提供）', 'other', {kind: 'warning'});
  define('0x020203DF08', '车辆提示 DF08（正文未提供）', 'other', {kind: 'warning'});
  define('0x0204040001', '机油液量记录', 'fluids');
  define('0x0204040003', '机油液位记录 1', 'fluids');
  define('0x0204040004', '机油显示状态（枚举未核实）', 'fluids', {kind: 'unknown-enum'});
  define('0x0204040006', '机油液位记录 2', 'fluids');
  define('0x0204040007', '机油液位记录 3', 'fluids');
  define('0x02040C0001', '油液附加记录 0C0001', 'fluids', {mappingNote: '未确定油液子类型'});
  define('0x0301010001', '驻车灯', 'body', {kind: 'light'});
  define('0x0301020001', '车外温度（原始单位）', 'other');
  define('0x0301030001', '驻车制动', 'body', {kind: 'brake'});
  define('0x0301030003', '电能管理记录（原始值）', 'energy', {mappingNote: '不能据此称为动力电池电量'});
  define('0x0301030004', '车速', 'energy');
  define('0x0301030005', '总剩余续航', 'energy');
  define('0x0301030006', '主动力剩余续航', 'energy');
  define('0x0301030007', '主动力类型', 'energy', {kind: 'engine-type'});
  define('0x0301030008', '备用动力续航', 'energy');
  define('0x0301030009', '备用动力类型', 'energy', {kind: 'engine-type'});
  define('0x030103000A', '燃油余量', 'energy');
  define('0x030103000B', '燃油余量计算状态', 'energy', {kind: 'calculation'});
  define('0x030103000D', '燃气余量记录', 'energy');

  for (let i = 1; i <= 18; i++) {
    const part = ['锁止状态', '关闭状态', '安全锁状态'][(i - 1) % 3];
    const kind = ['lock', 'closure', 'safe-lock'][(i - 1) % 3];
    const record = Math.floor((i - 1) / 3) + 1;
    const position=['左前门','左后门','右前门','右后门','后备箱','引擎盖'][record-1];
    const verified=kind==='closure';
    define('0x030104' + i.toString(16).padStart(4, '0'), verified?position:`附加锁止信息 ${record} · ${part}`, 'body', {
      kind, record, position:verified?position:'', positionVerified:verified,
      mappingNote:verified?'官方 SDK 单字段变异验证了此部位的开闭状态':'锁止子字段仍保留原值；不根据单条记录判断整车门锁'
    });
  }
  const windows = [
    [1, 1, false], [2, 1, true], [3, 2, false], [4, 2, true],
    [5, 3, false], [6, 3, true], [7, 4, false], [8, 4, true],
    [9, 5, false], [11, 6, false], [12, 6, true],
    [13, 7, false], [15, 8, false], [17, 9, false]
  ];
  for (const [id, record, opening] of windows) {
    const position=({1:'左前车窗',3:'左后车窗',5:'右前车窗',7:'右后车窗',11:'天窗'})[id];
    define('0x030105' + id.toString(16).padStart(4, '0'),
      position||`车窗附加信息 ${record} · ${opening ? '开启比例' : '状态'}`, 'body', {
        kind: opening ? 'window-opening' : 'window', record, position:position||'',positionVerified:!!position,
        mappingNote:position?'官方 SDK 单字段变异验证了此车窗位置':'附加字段保留原值，不推定具体部位'
      });
  }
  for (let i = 1; i <= 15; i++) {
    define('0x030106' + i.toString(16).padStart(4, '0'), `轮胎记录 ${i}（类型未核实）`, 'tyres', {
      kind: 'tyre', record: i, positionVerified: false,
      mappingNote: '当前 textId 为 tyre_invalid；未确定位置及压力/温度等子类型'
    });
  }
  Object.freeze(definitions);

  const descriptions = Object.freeze({
    door_locked: '已锁止', door_unlocked: '未锁止', door_closed: '已关闭', door_open: '开启',
    door_unsafe: '未处于安全锁状态',
    window_closed: '已关闭', window_open: '开启', window_unsupported: '不支持',
    window_invalid: '无有效数据', tyre_invalid: '无有效读数', not_supported: '不支持',
    engine_type_gasoline: '汽油', engine_type_unsupported: '不支持',
    parking_brake_active: '驻车制动已启用', status_parking_light_off: '驻车灯关闭',
    range_error: '续航数据无效', gas_level_error: '燃气数据无效',
    fuel_level_calculated: '燃油余量为计算值'
  });
  const categories = Object.freeze({energy: '动力', fluids: '油液', body: '车身', tyres: '轮胎', other: '其他'});
  const labels = Object.freeze({valid: '已上报', invalid: '无效数据', unsupported: '不支持', unreported: '未上报', unknown: '含义未核实'});
  const first = (f, key) => {
    const values = f && f.children && f.children[key];
    return Array.isArray(values) && values.length ? String(values[0].text == null ? '' : values[0].text) : '';
  };
  const code = f => String(f && f.code || '').toUpperCase();
  const definition = f => definitions[code(f)] || {name: `原始字段 ${f && f.code || '未知'}`, category: 'other', kind: 'unknown', positionVerified: false, mappingNote: '该编码尚无语义映射'};
  const category = f => definition(f).category;
  const name = f => definition(f).name;
  const fields = snapshot => {
    const data = snapshot && snapshot.document;
    return data && Array.isArray(data.fields) ? data.fields : snapshot && Array.isArray(snapshot.fields) ? snapshot.fields : [];
  };
  const get = (snapshot, wanted) => fields(snapshot).find(f => code(f) === String(wanted || '').toUpperCase());
  const rawNumber = raw => /^-?\d+(?:\.\d+)?$/.test(raw.trim()) && Number.isFinite(Number(raw)) ? Number(raw) : null;

  function statusMeaning(f) {
    const text = first(f, 'textId');
    const kind = definition(f).kind;
    const allowed = {
      lock: ['door_locked', 'door_unlocked'], closure: ['door_closed', 'door_open'],
      'safe-lock': ['door_unsafe'], window: ['window_closed', 'window_open'],
      light: ['status_parking_light_off'], brake: ['parking_brake_active'],
      'engine-type': ['engine_type_gasoline'], calculation: ['fuel_level_calculated']
    };
    return allowed[kind] && allowed[kind].includes(text) ? descriptions[text] : '';
  }

  function validity(f) {
    const raw = first(f, 'value'), textId = first(f, 'textId'), d = definition(f);
    let kind, reason;
    if (!f) { kind = 'unreported'; reason = '该字段尚未上报'; }
    else if (/unsupported|not_supported/.test(textId)) { kind = 'unsupported'; reason = '服务器明确标记不支持'; }
    else if (/invalid|(?:^|_)error(?:$|_)/.test(textId)) { kind = 'invalid'; reason = '服务器明确标记数据无效'; }
    else if (rawNumber(raw) === -1 && !d.signedInterval) { kind = 'unreported'; reason = '原值为 -1，不能作为有效测量值'; }
    else if (d.kind === 'warning') { kind = 'unknown'; reason = '仅返回提示编码，未提供消息正文'; }
    else if (d.kind === 'unknown-enum') { kind = 'unknown'; reason = '已保留状态编码，尚未核实枚举含义'; }
    else if (statusMeaning(f)) { kind = 'valid'; reason = '按字段编码和 textId 展示，不从数值推测状态'; }
    else if (!raw.trim()) { kind = 'unreported'; reason = '服务器未返回可展示的值'; }
    else if (['lock', 'closure', 'safe-lock', 'window', 'light', 'brake', 'engine-type', 'calculation'].includes(d.kind)) {
      kind = 'unknown'; reason = '状态值已保留，但 textId 未匹配此字段的已知含义';
    } else { kind = 'valid'; reason = d.signedInterval ? '保养间隔允许负数，负数不按缺失处理' : '原始值已上报'; }
    return {kind, label: labels[kind], reason, hasValue: raw.trim() !== '', rawValue: raw, textId};
  }
  const invalid = f => validity(f).kind !== 'valid';
  const numeric = f => validity(f).kind === 'valid' ? rawNumber(first(f, 'value')) : null;

  const zonedIso = value => typeof value === 'string' && /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)$/.test(value);
  const localIso = value => typeof value === 'string' && /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?$/.test(value);
  const zonedTime = value => zonedIso(value) && Number.isFinite(Date.parse(value)) ? Date.parse(value) : null;
  function formatTime(value) {
    if (value === null || value === undefined || value === '') return '时间未知';
    if (localIso(value)) return value.replace('T', ' ') + '（车辆时间，未附时区）';
    if (typeof value !== 'number' && !zonedIso(value)) return '时间未知';
    const date = new Date(value);
    if (!Number.isFinite(date.getTime())) return '时间未知';
    return new Intl.DateTimeFormat('zh-CN', {timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false}).format(date);
  }
  function times(f) {
    const attrs = f && f.attributes || {};
    const capturedAt = String(attrs.tsCarCaptured || '');
    const sentAtUtc = String(attrs.tsCarSentUtc || '');
    const serverReceivedAtUtc = String(attrs.tsTssReceivedUtc || '');
    const uploadedAtUtc = zonedTime(serverReceivedAtUtc) !== null ? serverReceivedAtUtc : zonedTime(sentAtUtc) !== null ? sentAtUtc : '';
    return {
      capturedAt, capturedAtLabel: formatTime(capturedAt), capturedAtHasTimezone: zonedIso(capturedAt),
      sentAtUtc, serverReceivedAtUtc, uploadedAtUtc,
      uploadedAtLabel: formatTime(uploadedAtUtc), uploadedAtMs: zonedTime(uploadedAtUtc)
    };
  }
  function semantic(f) {
    const d = definition(f), state = validity(f), raw = first(f, 'value'), unit = first(f, 'unit');
    const meaning = statusMeaning(f);
    const displayValue = state.kind === 'valid' ? meaning || (raw.trim() ? raw + (unit ? ' ' + unit : '') : '—')
      : state.kind === 'unknown' && raw.trim() ? raw + (unit ? ' ' + unit : '') + '（含义未核实）'
      : state.kind === 'unreported' ? '—' : state.label;
    return Object.assign({
      code: f && f.code || '', name: name(f), category: d.category, categoryLabel: categories[d.category],
      kind: d.kind, rawValue: raw, value: state.kind === 'valid' ? raw : '—', unit, textId: state.textId,
      displayValue, meaning, numeric: numeric(f), validity: state.kind, validityLabel: state.label,
      validityReason: state.reason, positionVerified: !!d.positionVerified,
      mappingVerified: !!definitions[code(f)] && !!d.positionVerified && !d.mappingNote && state.kind !== 'unknown', mappingNote: d.mappingNote || '',
      detail: {attributes: f && f.attributes || {}, children: f && f.children || {}}
    }, times(f));
  }
  function timestamp(snapshot) {
    const values = fields(snapshot).map(f => times(f).uploadedAtMs).filter(value => value !== null);
    return values.length ? Math.max(...values) : null;
  }

  function aggregate(snapshot, kind, texts, closedText, mixedText) {
    const matched = fields(snapshot).filter(f => definition(f).kind === kind);
    const valid = matched.filter(f => validity(f).kind === 'valid' && texts.includes(first(f, 'textId')));
    const allSame = valid.length > 0 && valid.every(f => first(f, 'textId') === texts[0]);
    return {label: !valid.length ? '—' : allSame ? closedText : mixedText,
      reportedCount: matched.length, validCount: valid.length, unavailableCount: matched.length - valid.length,
      complete: matched.length > 0 && valid.length === matched.length, positionVerified: false,
      codes: valid.map(f => f.code), note: '仅汇总已明确 textId 的上报记录，不推定具体部位或未上报部位状态'};
  }
  function summary(snapshot, now) {
    const list = fields(snapshot), counts = {total: list.length, valid: 0, invalid: 0, unsupported: 0, unreported: 0, unknown: 0};
    const categoryCounts = {energy: 0, fluids: 0, body: 0, tyres: 0, other: 0};
    for (const f of list) { counts[validity(f).kind]++; categoryCounts[category(f)]++; }
    const tyreFields = list.filter(f => category(f) === 'tyres');
    const captureTimes = Array.from(new Set(list.map(f => times(f).capturedAt).filter(Boolean))).sort();
    const uploaded = list.map(f => times(f).uploadedAtMs).filter(value => value !== null);
    const at = Number.isFinite(now) ? now : Date.now();
    const staleFieldCount = list.filter(f => { const ms = times(f).uploadedAtMs; return ms !== null && at - ms > 86400000; }).length;
    return Object.assign({}, counts, {counts, categoryCounts, staleFieldCount,
      capturedAtLatest: captureTimes.length ? captureTimes[captureTimes.length - 1] : '',
      capturedAtEarliest: captureTimes.length ? captureTimes[0] : '',
      uploadedAtLatest: uploaded.length ? Math.max(...uploaded) : null,
      uploadedAtEarliest: uploaded.length ? Math.min(...uploaded) : null,
      locks: aggregate(snapshot, 'lock', ['door_locked', 'door_unlocked'], '上报门锁已锁', '上报门锁记录含未锁止'),
      closures: aggregate(snapshot, 'closure', ['door_closed', 'door_open'], '上报开口已关', '上报开口记录含开启'),
      windows: aggregate(snapshot, 'window', ['window_closed', 'window_open'], '上报车窗已关', '上报车窗记录含开启'),
      tyres: {reportedCount: tyreFields.length, validCount: tyreFields.filter(f => validity(f).kind === 'valid').length,
        label: !tyreFields.length ? '—' : tyreFields.every(f => invalid(f)) ? '暂无有效读数' : '已有原始记录',
        positionVerified: false, note: '记录数量不是轮胎数量，未核实位置及测量类型'}
    });
  }
  function fresh(snapshot, now) {
    const list = fields(snapshot), history = snapshot && snapshot.source === 'imported';
    if (!list.length) return {kind: 'neutral', title: '等候第一份车况', detail: '连接后显示车辆实际采集时间与上传时间。'};
    const ts = timestamp(snapshot), at = Number.isFinite(now) ? now : Date.now();
    if (ts === null) return {kind: 'old', title: history ? '已导入历史车况' : '车辆时间待确认', detail: '缺少带时区的上传时间；车辆采集时间原样保留，不推定时区。'};
    if (ts > at + 300000) return {kind: 'old', title: '记录时间待核对', detail: '最新上传时间晚于当前时间，不能据此判断车况新旧。'};
    const stale = summary(snapshot, at).staleFieldCount;
    return {kind: history || stale ? 'old' : 'fresh',
      title: history ? '已导入历史车况' : at - ts > 86400000 ? '车辆数据已超过 24 小时' : stale ? '部分字段超过 24 小时' : '已读取云端车况',
      detail: '最新上传：' + formatTime(ts) + '（北京时间）' + (stale ? ` · ${stale} 个字段超过 24 小时` : '')
        + (history ? ' · 导入文件不代表当前车况' : '')};
  }
  function find(snapshot, query, wantedCategory) {
    const q = String(query || '').trim().toLowerCase(), cat = wantedCategory || 'all';
    return fields(snapshot).filter(f => {
      const d = definition(f), matches = cat === 'all' || category(f) === cat
        || cat === 'doors' && ['lock', 'closure', 'safe-lock'].includes(d.kind)
        || cat === 'windows' && ['window', 'window-opening'].includes(d.kind);
      if (!matches) return false;
      const s = semantic(f);
      return !q || [s.name, s.code, s.rawValue, s.unit, s.textId, s.displayValue, s.validityLabel, s.mappingNote].join(' ').toLowerCase().includes(q);
    });
  }
  return Object.freeze({first, category, name, invalid, numeric, fields, get, timestamp, fresh, formatTime, find,
    descriptions, definitions, categories, definition, semantic, summary, validity, times});
});
