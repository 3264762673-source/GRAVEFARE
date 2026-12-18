class_name SdkStorageListResult
extends SdkResult

var data: SdkStoragePage

static func from_data(raw: SdkDataResult, options: Dictionary) -> SdkStorageListResult:
	var result := SdkStorageListResult.new(raw.status_code, raw.error)
	if not raw.ok: return result
	result.data = SdkStoragePage.from_wire(raw.data, options)
	if result.data == null:
		return SdkStorageListResult.new(502, SdkError.new("STORAGE_RESULT_INVALID", "Storage list returned an invalid page"))
	return result
