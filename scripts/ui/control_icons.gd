extends RefCounted
## 원본: Excavator-Simulation/site-prototype/scripts/control_icons.gd
## 조작 바 그림(72×51)과 램프·패널용 선 아이콘(24×24)을 SVG 문자열로 그린다.
## 굴착기 실루엣을 지게차 측면 실루엣(차체·캐빈·마스트·포크, 포크는 오른쪽)으로 교체했다.

const WHEELS := '<circle cx="15" cy="41" r="5.2" fill="#2a2b27" stroke="#141512" stroke-width="1.2"/><circle cx="15" cy="41" r="2" fill="#a59a7c"/><circle cx="37" cy="40.5" r="6.4" fill="#2a2b27" stroke="#141512" stroke-width="1.2"/><circle cx="37" cy="40.5" r="2.4" fill="#a59a7c"/>'
const BODY := '<path d="M5 25h7l2-3h20l5 4v10H8l-3-3z" fill="#e2a83b" stroke="#332a1c" stroke-width="1.3" stroke-linejoin="round"/><path d="M5 25h7v11H8l-3-3z" fill="#7a6a4c" stroke="#332a1c" stroke-width="1.1"/>'
const GUARD := '<path d="M15 22V10h17l3 14M15 10l-2 0M24 10v12" fill="none" stroke="#2d2f2c" stroke-width="2" stroke-linejoin="round"/><path d="M19 22v-5h5l1 5z" fill="#3c4542"/>'
const MAST := 'M40 5h4v35h-4z'
const TICKS := '#fcf3db'


## 24×24 선 아이콘. 색은 tint.
static func symbol(kind: String, tint: Color) -> ImageTexture:
	var path := ""
	match kind:
		"cash":
			path = "M3 7h18v11H3z M5 5h14 M9 13l1.5 2 1.5-4 1.5 4 1.5-2"
		"tier":
			path = "M12 3l7 4v6l-7 8-7-8V7z M9 12l3-3 3 3 M9 15l3-3 3 3"
		"clock":
			path = "M12 3a9 9 0 1 0 .01 0z M12 7v5l3 2"
		"mission":
			path = "M5 21V4m0 0h12l-3 4 3 4H5"
		"gauge", "speed":
			path = "M3 17a9 9 0 0 1 18 0 M12 17l4-6"
		"fork":
			path = "M7 3v17h13 M7 14h9 M11 3v11"
		"tilt":
			path = "M9 20L13 4 M13 4l2 .5 M9 20h11 M6 9a8 8 0 0 1 3-4"
		"weight":
			path = "M6 9h12l2 11H4z M9 9a3 3 0 1 1 6 0"
		"tip":
			path = "M4 20h16 M7 20l3-9h6l2 4 M14 7l3-3 M17 4v3h-3 M8 16a1.5 1.5 0 1 0 .01 0"
		"belt":
			path = "M12 3a2 2 0 1 0 .01 0z M8 9h8l1 8H7z M8 9l9 8 M9 21l1-4 M15 21l-1-4"
		"parking":
			path = "M12 3a9 9 0 1 0 .01 0z M10 17V7h3a3 3 0 0 1 0 6h-3"
		"engine", "key":
			path = "M8 10a4 4 0 1 0 .01 0z M12 12h9 M18 12v3 M21 12v2"
		"headlamp":
			path = "M10 6c-4 0-6 3-6 6s2 6 6 6z M14 8h6 M14 12h7 M14 16h6"
		"beacon":
			path = "M7 20h10 M8 20v-7a4 4 0 0 1 8 0v7 M12 3v3 M4 7l2 2 M20 7l-2 2"
		"horn":
			path = "M4 10h4l7-5v14l-7-5H4z M18 8q2 4 0 8"
		"phone":
			path = "M8 3h8a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z M11 18h2 M10 5h4"
		"camera":
			path = "M4 8h4l2-3h4l2 3h4v11H4z M12 10a3 3 0 1 0 .01 0z"
		"steer":
			path = "M12 3a9 9 0 1 0 .01 0z M12 9a3 3 0 1 0 .01 0z M3.5 11h5.6 M14.9 11h5.6 M12 15v6"
		"warn":
			path = "M12 4l9 16H3z M12 10v5 M12 17.5v.5"
		"map", "overview":
			path = "M4 6l5-2 6 2 5-2v14l-5 2-6-2-5 2z M9 4v14 M15 6v14"
		"locate":
			path = "M12 8a4 4 0 1 0 .01 0z M12 3v3 M12 18v3 M3 12h3 M18 12h3"
		"play":
			path = "M8 5l11 7-11 7z"
		"pause":
			path = "M8 5v14 M16 5v14"
		"back":
			path = "M11 6l-7 6 7 6 M20 6l-7 6 7 6"
		"forward":
			path = "M13 6l7 6-7 6 M4 6l7 6-7 6"
		"start":
			path = "M6 5v14 M18 6l-9 6 9 6z"
		"wrench":
			path = "M15 4a5 5 0 0 0-4.6 7L4 17.4 6.6 20l6.4-6.4A5 5 0 0 0 20 9l-3 3-3-1-1-3z"
		"gear":
			path = "M12 8a4 4 0 1 0 .01 0z M12 2v3 M12 19v3 M2 12h3 M19 12h3 M5 5l2 2 M17 17l2 2 M5 19l2-2 M17 7l2-2"
		"check":
			path = "M5 12l5 5 9-10"
		"manual":
			path = "M12 6v14 M12 6C9 4 6 4 3 5v14c3-1 6-1 9 1 3-2 6-2 9-1V5c-3-1-6-1-9 1"
		"excavator":
			path = "M4 16h8a2 2 0 0 1 0 4H4a2 2 0 0 1 0-4z M5 16v-5h6l2 5 M10 11l5-6 4 2 1 8 M18 15h4l-1 4h-3z"
		"replay":
			path = "M4 10a8 8 0 1 1 1 7 M3 5v5h5 M11 9l5 3-5 3z"
		"sharing":
			path = "M7.5 10.5l8-4 M7.5 13.5l8 4 M8 12a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z M21 5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z M21 19a2.5 2.5 0 1 1-5 0 2.5 2.5 0 0 1 5 0z"
		"power":
			path = "M12 3v9 M7 6a8 8 0 1 0 10 0"
		"return":
			path = "M20 12H4 M10 6l-6 6 6 6"
		_:
			path = "M12 3a9 9 0 1 0 .01 0z"
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="%s" stroke="#%s" fill="none" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"/></svg>'
	image.load_svg_from_string(svg % [path, tint.to_html(false)], 2.0)
	return ImageTexture.create_from_image(image)


## 조작 바 카드 그림(72×51).
static func texture(kind: String) -> ImageTexture:
	var art := ""
	match kind:
		"drive":
			art = vehicle("all", "translate(2 -6) scale(.92)") + line("M8 47h50m-46-3-4 3 4 3m42-6 4 3-4 3")
		"steer":
			art = ('<g transform="translate(20 6) scale(1.4)"><path d="M12 3a9 9 0 1 0 .01 0z M12 9a3 3 0 1 0 .01 0z M3.5 11h5.6 M14.9 11h5.6 M12 15v6" fill="none" stroke="#e2a83b" stroke-width="2" stroke-linecap="round"/></g>' +
				line("M10 30q-4-12 6-20m-5 0 5 0 0 5M62 30q4-12-6-20m5 0-5 0 0 5"))
		"lift":
			art = vehicle("forks", "translate(-2 0) scale(.92)", -10) + line("M64 6v16m-3-13 3-3 3 3m-6 10 3 3 3-3")
		"tilt":
			art = vehicle("mast", "translate(-2 0) scale(.92)") + line("M57 6q8 3 9 12m-4-2 4 2 1-4")
		"shift":
			art = vehicle("forks", "translate(-2 0) scale(.92)") + line("M48 47h18m-15-3-3 3 3 3m12-6 3 3-3 3")
		"horn":
			art = '<g transform="translate(14 6) scale(1.6)"><path d="M4 10h4l7-5v14l-7-5H4z" fill="#e2a83b" stroke="#332a1c" stroke-width="1.1"/></g>' + line("M46 14q5 10 0 20M53 9q8 15 0 30")
		"camera":
			art = '<path d="M16 16h12l4-5h10l4 5h10v23H16z" fill="#91b4a4" stroke="#242e28" stroke-width="1.6"/><circle cx="36" cy="27" r="8" fill="#26433a" stroke="#e8d6a5" stroke-width="2"/><circle cx="38" cy="24" r="2.7" fill="#d2ece4"/>' + line("M8 20v-9h9m39 0h8v9m-8 22h8v-9M8 33v9h9")
		"direction":
			art = ('<path d="M24 8h24v35H24z" fill="#3a4042" stroke="#14181a" stroke-width="1.6" rx="3"/>' +
				'<path d="M36 13v25" stroke="#7b867d" stroke-width="2.4"/><circle cx="36" cy="16" r="4.4" fill="#6fd08c" stroke="#123826" stroke-width="1.2"/>' +
				'<text x="12" y="19" font-family="Arial" font-weight="bold" font-size="9" fill="#fcf3db">F</text><text x="12" y="29" font-family="Arial" font-weight="bold" font-size="9" fill="#fcf3db">N</text><text x="12" y="39" font-family="Arial" font-weight="bold" font-size="9" fill="#fcf3db">R</text>')
		"gear":
			art = '<path d="M20 14v23m16-23v23m16-23v23M20 25h32" fill="none" stroke="#8e9a91" stroke-width="3" stroke-linecap="round"/><circle cx="20" cy="14" r="4" fill="#e2a83b"/><circle cx="36" cy="14" r="4" fill="#e2a83b"/><circle cx="52" cy="14" r="4" fill="#e2a83b"/>'
		"parking":
			art = '<circle cx="36" cy="25" r="17" fill="#3a4042" stroke="#e8553f" stroke-width="3"/><path d="M31 35V15h7a6 6 0 0 1 0 12h-7" fill="none" stroke="#fcf3db" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"/>' + line("M12 12q-6 13 0 26M60 12q6 13 0 26")
		"lights":
			art = vehicle("all", "translate(-4 4) scale(.85)") + '<path d="M44 20l24-8v22z" fill="#ffe39a" opacity=".55"/><path d="M22 3h6v6h-6z" fill="#f2a93b" stroke="#332a1c"/>'
		"belt":
			art = '<g transform="translate(18 2) scale(1.9)"><path d="M12 3a2 2 0 1 0 .01 0z M8 9h8l1 8H7z M9 21l1-4 M15 21l-1-4" fill="#91b4a4" stroke="#242e28" stroke-width="1"/><path d="M8 9l9 8" stroke="#e8553f" stroke-width="2"/></g>'
		"phone":
			art = '<path d="M28 4h16a3 3 0 0 1 3 3v37a3 3 0 0 1-3 3H28a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3z" fill="#2c3234" stroke="#14181a" stroke-width="1.6"/><path d="M28 9h16v29H28z" fill="#a9c09a"/><path d="M31 18l10 10m0-10L31 28" stroke="#e8553f" stroke-width="3" stroke-linecap="round"/>' + line("M16 14q-4 10 0 20M56 14q4 10 0 20")
		"key":
			art = '<g transform="translate(14 4) scale(1.8)"><path d="M8 10a4 4 0 1 0 .01 0z M12 12h9 M18 12v3 M21 12v2" fill="none" stroke="#e2a83b" stroke-width="2" stroke-linecap="round"/></g>'
		"reset":
			art = vehicle("all", "translate(12 9) scale(.68)") + line("M16 17a21 21 0 1 1 1 21m-1-30v9h9")
		"inspect":
			art = '<path d="M24 10l22 24-10-.6-5 10z" fill="#dedfc6" stroke="#243029" stroke-width="1.6"/>' + line("M15 12l-5-3m13-4-1-4m11 8 4-4m10 32 7 7")
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="51" viewBox="0 0 72 51">%s</svg>'
	image.load_svg_from_string(svg % art, 2.0)
	return ImageTexture.create_from_image(image)


## 지게차 측면 실루엣 SVG 조각. highlight: all | mast | forks | body. fork_dy는 포크 세로 이동(음수 = 위).
static func vehicle(highlight: String, transform := "", fork_dy := 0.0) -> String:
	var full := highlight == "all"
	var mast_color := "#edb65d" if full or highlight == "mast" else "#a18759"
	var fork_color := "#d7cdb2" if full or highlight == "forks" else "#9a9581"
	var fy := 31.0 + fork_dy
	var carriage := '<path d="M44 %.1fh3v9h-3z" fill="%s" stroke="#322b20" stroke-width="1.1"/>' % [fy, mast_color]
	var forks := '<path d="M45 %.1fh20v2.4H45z" fill="%s" stroke="#322b20" stroke-width="1.1"/>' % [fy + 7.0, fork_color]
	return ('<g transform="%s">' % transform + BODY + GUARD + part(MAST, mast_color) + carriage + forks + WHEELS + "</g>")


static func part(path: String, color: String) -> String:
	return '<path d="%s" fill="%s" stroke="#322b20" stroke-width="1.3" stroke-linejoin="round"/>' % [path, color]


static func line(path: String) -> String:
	return '<path d="%s" fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>' % [path, TICKS]
