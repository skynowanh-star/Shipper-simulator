extends RefCounted
## Original, offline career story. No separate economy or blocking quest.
const CHAPTERS := [
	{"title":"01 · Ngày đầu ở thành phố","speaker":"Chị Mai • Chủ quán","line":"Mới lên thành phố hả em? Chị gửi đơn đầu tiên. Cứ chạy cẩn thận, giao tận cửa là được.","goal":"Hoàn thành đơn đầu tiên","metric":"delivered","target":1},
	{"title":"02 · Chữ tín","speaker":"Chị Mai • Chủ quán","line":"Khách khen em giao đồ còn nguyên. Quán nhỏ sống nhờ khách quen; cố giữ cái uy tín ấy nhé.","goal":"Giao tổng cộng 5 đơn đạt chất lượng","metric":"good","target":5},
	{"title":"03 · Những con hẻm quen","speaker":"Chú Tư • Khách hàng","line":"Thành phố rộng lắm. Biết từng con hẻm và từng cửa nhà thì đường xa cũng thành gần.","goal":"Giao đến 8 địa chỉ khác nhau","metric":"doors","target":8},
	{"title":"04 · Tan ca bình an","speaker":"Anh Hùng • Đồng nghiệp","line":"Tiền thêm một đơn không đáng để vượt đèn đỏ. Về nhà an toàn rồi mai mình chạy tiếp.","goal":"Kết thúc 3 ca có đơn, không giao lỗi và không vi phạm","metric":"clean","target":3},
	{"title":"05 · Dành dụm","speaker":"Cô Lan • Chủ trọ","line":"Có tiền nhớ để dành một ít phòng khi xe hư. Đời không chỉ có cuốc xe hôm nay.","goal":"Từng có 200.000đ trong tài khoản ngân hàng","metric":"savings","target":200000},
	{"title":"06 · Chiếc xe của mình","speaker":"Chú Bình • Thợ sửa xe","line":"Chiếc xe cũ đã đưa con đi xa rồi. Đổi xe bằng tiền mình làm ra, nhớ chăm nó cho tốt.","goal":"Sở hữu thêm một xe và hoàn thành 30 đơn","metric":"professional","target":30},
]
const ENDING := {"title":"Hành trình tự lập","speaker":"Nhật ký của bạn","line":"Từ một người mới đến, giờ mình đã biết từng ngõ phố, có khách tin tưởng và một chiếc xe tự mua. Ngày mai vẫn còn những chuyến hàng mới.","goal":"Đã hoàn thành câu chuyện chính. Tiếp tục làm việc tự do.","metric":"","target":0}

static func validated(raw: Variant, max_stop: int) -> Dictionary:
	var v: Dictionary = raw if raw is Dictionary else {}
	var doors: Array[int] = []
	var saved: Variant = v.get("doors", [])
	if saved is Array:
		for entry in saved:
			if not (entry is float or entry is int): continue
			var id := int(entry)
			if id >= 0 and id < max_stop and not doors.has(id): doors.append(id)
	return {"good": maxi(0,int(v.get("good",0))),"doors":doors,"clean":maxi(0,int(v.get("clean",0))),"savings":clampi(int(v.get("savings",0)),0,1000000000)}

static func status(progress: Dictionary, total: int, has_vehicle: bool) -> Dictionary:
	var metrics := {"delivered":total,"good":int(progress.good),"doors":progress.doors.size(),"clean":int(progress.clean),"savings":int(progress.savings),"professional":total}
	var completed := 0
	for chapter in CHAPTERS:
		var current := int(metrics[chapter.metric])
		if current < int(chapter.target) or (chapter.metric == "professional" and not has_vehicle):
			var result: Dictionary = chapter.duplicate()
			result.current = mini(current, int(chapter.target))
			if chapter.metric == "professional":
				result.extra = "Đã có xe mới." if has_vehicle else "Còn cần mua thêm một xe."
			result.completed = completed
			result.total = CHAPTERS.size()
			return result
		completed += 1
	var result: Dictionary = ENDING.duplicate()
	result.current = 0
	result.completed = completed
	result.total = CHAPTERS.size()
	return result
