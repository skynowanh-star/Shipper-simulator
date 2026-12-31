extends RefCounted
## Chỉ dẫn hướng tới điểm đến có hysteresis + debounce để `QUAY ĐẦU` không nháy/lật khi xe ở gần đích.
## Một instance duy nhất (do Minimap giữ) cấp cả nhãn HUD lẫn mũi tên minimap để hai nơi luôn đồng bộ.

const STRAIGHT_ENTER := 20.0 # |bearing| < 20° -> THẲNG
const STRAIGHT_EXIT := 28.0  # đang THẲNG chỉ thoát khi |bearing| >= 28°
const UTURN_ENTER := 145.0   # |bearing| >= 145° -> QUAY ĐẦU
const UTURN_EXIT := 130.0    # đang QUAY ĐẦU chỉ thoát khi |bearing| <= 130°

const LABELS := {
	"straight": "↑ THẲNG", "left": "↰ RẼ TRÁI", "right": "↱ RẼ PHẢI", "uturn": "↩ QUAY ĐẦU",
}

var hint := "straight"
var bearing := 0.0 # độ, đã làm mượt, (-180, 180]; dương = bên phải
var near := false  # true khi cách đích < near_enter (thoát khi > near_exit)
var _candidate := ""
var _candidate_time := 0.0

func reset() -> void:
	hint = "straight"
	bearing = 0.0
	near = false
	_candidate = ""
	_candidate_time = 0.0

func label() -> String:
	return LABELS[hint]

## Phân loại thuần theo trạng thái hiện tại (hysteresis, không có thời gian).
static func classify(b: float, current: String) -> String:
	var a := absf(b)
	var side := "right" if b > 0.0 else "left"
	match current:
		"straight":
			if a < STRAIGHT_EXIT:
				return "straight"
		"uturn":
			if a > UTURN_EXIT:
				return "uturn"
		_:
			if a < STRAIGHT_ENTER:
				return "straight"
	if a >= UTURN_ENTER:
		return "uturn"
	if a < STRAIGHT_ENTER:
		return "straight"
	return side

## Cập nhật mỗi frame. raw_bearing_deg: góc tới đích so với mũi xe; dist: mét phẳng tới đích.
func update(raw_bearing_deg: float, dist: float, delta: float) -> String:
	var near_enter := float(Config.NAV.near_enter)
	var near_exit := float(Config.NAV.near_exit)
	if near:
		if dist > near_exit:
			near = false
	elif dist < near_enter:
		near = true
	# Gần đích góc đổi rất nhanh -> làm mượt chậm hơn.
	var rate := 2.5 if near else 7.0
	var smooth := lerp_angle(deg_to_rad(bearing), deg_to_rad(raw_bearing_deg), 1.0 - exp(-maxf(delta, 0.0) * rate))
	bearing = wrapf(rad_to_deg(smooth), -180.0, 180.0)
	var wanted := classify(bearing, hint)
	if wanted == hint:
		_candidate = ""
		_candidate_time = 0.0
		return hint
	if wanted != _candidate:
		_candidate = wanted
		_candidate_time = 0.0
	_candidate_time += delta
	var need := float(Config.NAV.hold_near) if near else float(Config.NAV.hold_far)
	if near and wanted == "uturn":
		need *= 1.5 # quay đầu sát đích phải ổn định lâu hơn mới hiện
	if _candidate_time >= need:
		hint = wanted
		_candidate = ""
		_candidate_time = 0.0
	return hint
