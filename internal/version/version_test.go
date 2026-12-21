package version

import (
	"regexp"
	"testing"
)

var semver = regexp.MustCompile(`^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$`)

func TestStringIsSemver(t *testing.T) {
	got := String()
	if !semver.MatchString(got) {
		t.Fatalf("String() = %q, want a semantic version", got)
	}
}

func TestStringHasNoVPrefix(t *testing.T) {
	if got := String(); got != "" && got[0] == 'v' {
		t.Fatalf("String() = %q, want no leading v", got)
	}
}
