extends RefCounted
## 교대 근무 보상과 최근 등급을 저장한다.

const PATH := "user://progress.save"
const DELIVERY_PAY := 15000
const GRADE_SCALE := {"S": 1.5, "A": 1.25, "B": 1.0, "C": 0.7, "D": 0.4}


static func load_data(path := PATH) -> Dictionary:
	var defaults := {"version": 1, "cash": 0, "xp": 0, "tier": 1, "recent_grades": [], "upgrades": []}
	if not FileAccess.file_exists(path):
		return defaults
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary and int(parsed.get("version", 0)) == 1:
		defaults.merge(parsed, true)
	return defaults


static func award(progress: Dictionary, report: Dictionary) -> Dictionary:
	var earned := progress.duplicate(true)
	var delivered := int(report["metrics"]["loads_delivered"])
	var clean := int(report["metrics"]["clean_hazards"])
	var grade: String = report["grade"]
	earned["cash"] = int(earned["cash"]) + roundi(DELIVERY_PAY * delivered * float(GRADE_SCALE.get(grade, 1.0)))
	earned["xp"] = int(earned["xp"]) + delivered * 10 + clean * 15
	@warning_ignore("integer_division")
	earned["tier"] = 1 + int(earned["xp"]) / 100
	var grades: Array = earned["recent_grades"]
	grades.push_front(grade)
	if grades.size() > 5:
		grades.resize(5)
	return earned


static func save(progress: Dictionary, path := PATH) -> Error:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK:
			return mkdir_error
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(progress))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(tmp, path)
