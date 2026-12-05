extends RefCounted

const TRACKS := '<rect x="5" y="34" width="37" height="11" rx="5.5" fill="#554f43" stroke="#211e18" stroke-width="1.4"/><rect x="8" y="37" width="31" height="5" rx="2.5" fill="#262a25"/><g fill="#c3a774"><circle cx="12" cy="39.5" r="1.7"/><circle cx="19" cy="39.5" r="1.3"/><circle cx="26" cy="39.5" r="1.3"/><circle cx="35" cy="39.5" r="1.7"/></g>'
const BODY := '<path d="M6 26h11l3 5h17v4H6z" fill="#b48745" stroke="#332a1c" stroke-width="1.2"/><path d="M13 17h16l4 13H13z" fill="#e8d6a5" stroke="#332a1c" stroke-width="1.2"/><path d="M16 20h10l3.1 7.5H16z" fill="#82adaa"/><path d="M22.4 20v8" stroke="#e8d6a5" stroke-width="1.1"/>'
const BOOM := 'M30 29l8-17 9-4 6 4-4 5-9 3-6 12z'
const STICK := 'M48 13l5-1 8 18-5 3z'
const BUCKET := 'M55 31l5-2 1 5 8 2-3 6h-9l-4-3v-4z'
const BUCKET_TEETH := '<path d="M66 41l1.3 2.6m-4.5-2.6 1.2 2.6" stroke="#dad3be" stroke-width="2" stroke-linecap="round"/>'
const TICKS := '#fcf3db'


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
		"fuel":
			path = "M4 20h12 M6 20V5h8v15 M8 8h4v4H8z M14 13h2v3q0 3 3 2V9l-3-3 M17 7v4h2"
		"bucket":
			path = "M4 8h4l1-4h4l2 5 5 2v5l-5 3H8l-3-3z M16 19l1 2m2-3 1 2"
		"wrench":
			path = "M15 4a5 5 0 0 0-4.6 7L4 17.4 6.6 20l6.4-6.4A5 5 0 0 0 20 9l-3 3-3-1-1-3z"
		"track":
			path = "M5 9h14a3 3 0 0 1 0 6H5a3 3 0 0 1 0-6z M9 9v6 M15 9v6"
		"boom":
			path = "M4 20l8-13 8 5 M4 20h5 M12 7h-2 M20 12v3"
		"stick":
			path = "M5 7l10 3 5 9 M5 7h-1 M15 10l1-2"
		"locate":
			path = "M12 8a4 4 0 1 0 .01 0z M12 3v3 M12 18v3 M3 12h3 M18 12h3"
		"overview":
			path = "M4 6l5-2 6 2 5-2v14l-5 2-6-2-5 2z M9 4v14 M15 6v14"
		"eject":
			path = "M12 5l7 8H5z M5 18h14"
		"blade":
			path = "M3 16h18 M6 16l1.5-7h9L18 16 M6 19h12"
		"grade":
			path = "M3 17c5-5 8 1 18-4 M3 20h18"
		"brace":
			path = "M4 20l8-14 8 14z M12 11v4"
		"gauge":
			path = "M3 17a9 9 0 0 1 18 0 M12 17l4-6"
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="%s" stroke="#%s" fill="none" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round"/></svg>'
	image.load_svg_from_string(svg % [path,tint.to_html(false)],2.0)
	return ImageTexture.create_from_image(image)


static func texture(kind: String) -> ImageTexture:
	var art := ""
	match kind:
		"drive":
			art = (vehicle("all", "translate(2 -4) scale(.96)") +
				line("M13 47H54m-38-3-3 3 3 3m35-6 3 3-3 3"))
		"slew":
			art = (vehicle("all", "translate(2 1) scale(.94)") +
				line("M8 18C2 12 10 5 25 5c5 0 10 .7 13 1.8M32 2.7l6 4.1-7 .6"))
		"boom":
			art = vehicle("boom") + line("M55 4v11m-3-8 3-3 3 3m-6 5 3 3 3-3")
		"stick":
			art = vehicle("stick") + line("M60 12q8 5 9 16m-4-3 4 3 1-5")
		"bucket":
			art = ('<g transform="translate(-51 -37) scale(1.56)">' + part(BUCKET,"#d4cdb4") + BUCKET_TEETH + "</g>" +
				line("M17 24c-2-10 7-17 17-17m-4-3 4 3-4 3"))
		"blade":
			art = ('<g transform="translate(1 -1)">' + TRACKS + BODY + "</g>" +
				'<path d="M35 34l16-7 2 5-15 7z" fill="#9e855b"/><path d="M48 22h10l-4 13 6 5H43l6-6z" fill="#e9b864" stroke="#36291d" stroke-width="1.5"/><path d="M43 40h17" stroke="#e5dfc6" stroke-width="2"/>' +
				line("M64 22v17m-3-14 3-3 3 3m-6 11 3 3 3-3"))
		"grade":
			art = ('<path d="M37 46l9-2 7 1 6-3 12 4v4H37z" fill="#916c49"/>' +
				vehicle("bucket", "translate(0 -1) scale(.96)") +
				line("M45 47h23m-2-2 2 2-2 2M7 45h23"))
		"brace":
			art = ('<path d="M1 49l19-7 15-3 14-9 22 0v19z" fill="#a07952"/><path d="M34 39l15-9h20" stroke="#d2ad77" stroke-width="1.5"/>' +
				vehicle("all", "translate(3 14) rotate(-18 17 41) scale(.86)") +
				line("M54 45 66 37m-6 0h6v6"))
		"presets":
			art = (vehicle("all", "translate(3 0) scale(.92)") +
				'<g fill="#b9dfcd"><circle cx="46" cy="45.5" r="1.9"/><circle cx="54" cy="45.5" r="1.9"/><circle cx="62" cy="45.5" r="1.9"/></g>')
		"camera":
			art = '<path d="M16 16h12l4-5h10l4 5h10v23H16z" fill="#91b4a4" stroke="#242e28" stroke-width="1.6"/><circle cx="36" cy="27" r="8" fill="#26433a" stroke="#e8d6a5" stroke-width="2"/><circle cx="38" cy="24" r="2.7" fill="#d2ece4"/><path d="M50 20h2" stroke="#e8d6a5" stroke-width="2"/>' + line("M8 20v-9h9m39 0h8v9m-8 22h8v-9M8 33v9h9")
		"cab":
			art = '<path d="M13 8h46l-7 29H20z" fill="#334b46" stroke="#f0cd87" stroke-width="3"/><path d="M26 33v-7m20 7v-7" stroke="#e4e0c7" stroke-width="3"/><path d="M22 25h8m12 0h8M31 41h10" stroke="#f0cd87" stroke-width="3" stroke-linecap="round"/>'
		"reset":
			art = vehicle("all", "translate(12 9) scale(.68)") + line("M16 17a21 21 0 1 1 1 21m-1-30v9h9")
		"inspect":
			art = '<path d="M24 10l22 24-10-.6-5 10z" fill="#dedfc6" stroke="#243029" stroke-width="1.6"/>' + line("M15 12l-5-3m13-4-1-4m11 8 4-4m10 32 7 7")
	var image := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="51" viewBox="0 0 72 51">%s</svg>'
	image.load_svg_from_string(svg % art,2.0)
	return ImageTexture.create_from_image(image)


static func vehicle(highlight: String, transform := "") -> String:
	var full := highlight=="all"
	return ('<g transform="%s">' % transform + TRACKS + BODY +
		part(BOOM,"#edb65d" if full or highlight=="boom" else "#a18759") +
		part(STICK,"#edb65d" if full or highlight=="stick" else "#a18759") +
		'<path d="M42 18l8-4m3 4 3 8" stroke="#d1c4a7" stroke-width="1.25"/><circle cx="49.8" cy="13.3" r="1.4" fill="#514936"/>' +
		part(BUCKET,"#d7cdb2" if full or highlight=="bucket" else "#9a9581") + BUCKET_TEETH + "</g>")


static func part(path: String, color: String) -> String:
	return '<path d="%s" fill="%s" stroke="#322b20" stroke-width="1.3" stroke-linejoin="round"/>' % [path,color]


static func line(path: String) -> String:
	return '<path d="%s" fill="none" stroke="%s" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>' % [path,TICKS]
