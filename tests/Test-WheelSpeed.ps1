$ErrorActionPreference = 'Stop'
$bikeState = Get-Content -Raw (Join-Path $PSScriptRoot '../Assets/BikeState.cs')
$bikeManager = Get-Content -Raw (Join-Path $PSScriptRoot '../Assets/BikeManager.cs')
$ids = [regex]::Matches($bikeManager, '(?m)^\s*public static byte\[\] (SETTINGS|MOTION|TOTAL|RIDE|POWER)_ID\s*=\s*\{[^}]+\};')
if ($ids.Count -ne 5) { throw 'Expected five metric identifiers in BikeManager.cs' }

$stubs = @'
namespace UnityEngine {
    public class MonoBehaviour {}
    public static class Debug {
        public static void Log(object value) {}
    }
    public static class PlayerPrefs {
        public static float GetFloat(string key) {
            if (key == "WHEEL_DIAMETRER_M") return 0.57f;
            throw new System.NotSupportedException(key);
        }
        public static int GetInt(string key, int fallback) { return fallback; }
        public static void SetInt(string key, int value) { throw new System.NotSupportedException(key); }
    }
    public static class Mathf {
        public static int Clamp(int value, int min, int max) { throw new System.NotSupportedException(); }
        public static float Clamp(float value, float min, float max) { throw new System.NotSupportedException(); }
        public static float Clamp01(float value) { throw new System.NotSupportedException(); }
        public static int RoundToInt(float value) { throw new System.NotSupportedException(); }
    }
    public class AnimationCurve {
        public float Evaluate(float value) { throw new System.NotSupportedException(); }
    }
}
public class BikeManager {
    public static BikeManager instance;
    public UnityEngine.AnimationCurve dischargeCurve;
'@
$stubs += ($ids.Value -join [Environment]::NewLine) + '}'
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    $bikeState = $bikeState -replace 'BitConverter\.ToUInt16\((new byte\[\] \{[^}]+\})\)', 'BitConverter.ToUInt16($1, 0)'
    $bikeState = $bikeState -replace '(?m)^(\s*public \w+ \w+\(\)) => (\w+);', '$1 { return $2; }'
}
Add-Type -TypeDefinition ($bikeState + [Environment]::NewLine + $stubs) -IgnoreWarnings

function Assert-Near($Actual, $Expected, $Label) {
    if ([double]::IsNaN($Actual) -or [Math]::Abs($Actual - $Expected) -gt 0.001) {
        throw "$Label expected $Expected, got $Actual"
    }
}

foreach ($raw in @(0, 1, 1234, 65535)) {
    $id = [BikeManager]::MOTION_ID
    [byte[]]$frame = @($id[0], $id[1], ($raw -band 255), ($raw -shr 8), 0, 0, 0, 0, 0, 0)
    $state = [BikeState]::new()
    if (!$state.processData($frame)) { throw "Motion frame $raw was rejected" }

    $kmh = $raw / 100.0
    Assert-Near ($state.getWheelSpeed()) $kmh "Metric speed for $raw"
    Assert-Near ($state.getWheelRPM()) ($kmh / 0.57 / 0.1885) "Wheel RPM for $raw"
    if ($state.getReadableWheelSpeed() -ne ([double][single]$kmh).ToString('0.0')) { throw "Metric display for $raw" }

    $null = $state.toggleMetric($false)
    $mph = $kmh * 0.621371
    Assert-Near ($state.getWheelSpeed()) $mph "Imperial speed for $raw"
    if ($state.getReadableWheelSpeed() -ne ([double][single]$kmh * [double][single]0.621371).ToString('0.0')) { throw "Imperial display for $raw" }
}
Write-Output 'PASS: four motion frames, wheel RPM and both display modes'
