// Package version holds the build version of the seibi binary.
package version

// placeholder is replaced at release time. Pre-release builds report it as is.
const placeholder = "0.0.0-dev"

// String returns the version of this build.
func String() string {
	return placeholder
}
