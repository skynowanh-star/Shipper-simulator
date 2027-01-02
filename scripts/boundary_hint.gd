extends RefCounted
## Predict an approaching outer boundary, not a road running parallel to it.
## The actual OSM rectangle may not be centred or square.
static func approaching(bounds:Rect2, position:Vector2, velocity:Vector2, warn_distance:float)->bool:
	var lo:=bounds.position
	var hi:=bounds.end
	var v:=velocity
	if position.x<lo.x or position.x>hi.x or position.y<lo.y or position.y>hi.y:
		return true
	# Require motion towards the particular outer edge. Walking/driving
	# parallel beside the bank/boundary must not contradict valid GPS routes.
	return (position.x-lo.x<warn_distance and v.x<-.6) or (hi.x-position.x<warn_distance and v.x>.6) or (position.y-lo.y<warn_distance and v.y<-.6) or (hi.y-position.y<warn_distance and v.y>.6)

