class_name Geo
## 地理換算：經緯度 ↔ 球面座標、Web Mercator 圖磚座標、兩地距離、大圓航線。

const EARTH_R := 6371.0088             # 公里
const CIRC := 40075016.686             # 赤道周長（公尺）


## 經緯度（度）→ 單位球面（+Z 朝經度 0、+Y 朝北極）
static func vec(lat: float, lon: float) -> Vector3:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	return Vector3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))


## 單位球面 → [緯度, 經度]
static func ll(v: Vector3) -> Vector2:
	v = v.normalized()
	return Vector2(rad_to_deg(asin(clampf(v.y, -1.0, 1.0))), rad_to_deg(atan2(v.x, v.z)))


static func km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	return EARTH_R * vec(lat1, lon1).angle_to(vec(lat2, lon2))


static func wrap_lon(lon: float) -> float:
	return wrapf(lon, -180.0, 180.0)


## 經緯度 → 世界圖磚座標（z 層級的小數圖磚座標）
static func tile(lat: float, lon: float, z: int) -> Vector2:
	var n := float(1 << z)
	var la := deg_to_rad(clampf(lat, -85.0511, 85.0511))
	return Vector2((lon + 180.0) / 360.0 * n, (1.0 - log(tan(la) + 1.0 / cos(la)) / PI) / 2.0 * n)


static func tile_ll(x: float, y: float, z: int) -> Vector2:
	var n := float(1 << z)
	return Vector2(rad_to_deg(atan(sinh(PI * (1.0 - 2.0 * y / n)))), x / n * 360.0 - 180.0)


## 某緯度、某層級一塊圖磚的實際寬度（公尺）
static func tile_m(lat: float, z: int) -> float:
	return CIRC * cos(deg_to_rad(lat)) / float(1 << z)


static func in_taiwan(lat: float, lon: float) -> bool:
	return (lat > 21.8 and lat < 25.4 and lon > 119.9 and lon < 122.1) \
		or (lat > 23.1 and lat < 23.8 and lon > 119.3 and lon < 119.8) \
		or (lat > 24.36 and lat < 24.55 and lon > 118.2 and lon < 118.5)


static func ll_text(lat: float, lon: float) -> String:
	return "%.2f°%s　%.2f°%s" % [absf(lat), "N" if lat >= 0.0 else "S", absf(lon), "E" if lon >= 0.0 else "W"]


static func km_text(d: float) -> String:
	if d < 1.0:
		return "%d 公尺" % int(d * 1000.0)
	if d < 100.0:
		return "%.1f 公里" % d
	return "%d 公里" % int(round(d))
