class_name UserProfileResult
extends SdkResult
var profile: UserProfile
func _init(value: UserProfile = null, status := 200, issue: SdkError = null) -> void:
	super(status, issue)
	profile = value.copy() if value != null else null
	if issue == null and value == null:
		status_code = 502
		error = SdkError.new("PROFILE_RESPONSE_INVALID", "Invalid profile response")
func copy() -> UserProfileResult: return UserProfileResult.new(profile, status_code, error.copy() if error != null else null)
