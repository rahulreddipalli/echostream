# Read-only Winsock capability check for the active interfaces. No adapter changes.
param([Parameter(Mandatory)][string[]]$Name)
$ErrorActionPreference = 'Stop'
if (-not ('EchoTx' -as [type])) {
    Add-Type -TypeDefinition @'
using System.Runtime.InteropServices;
public static class EchoTx {
    // Windows SDK iphlpapi.h INTERFACE_TIMESTAMP_CAPABILITIES (v1)
    [StructLayout(LayoutKind.Sequential)]
    public struct Caps {
        public ulong Frequency;
        public byte CrossTimestamp;
        public byte Ptp4EventRx, Ptp4AllRx, Ptp4EventTx, Ptp4AllTx;
        public byte Ptp6EventRx, Ptp6AllRx, Ptp6EventTx, Ptp6AllTx;
        public byte HwRx, HwTx, HwTaggedTx, SwRx, SwTx, SwTaggedTx;
    }
    [DllImport("iphlpapi.dll")]
    public static extern uint ConvertInterfaceIndexToLuid(uint index, out ulong luid);
    [DllImport("iphlpapi.dll")]
    public static extern uint GetInterfaceActiveTimestampCapabilities(ref ulong luid, out Caps caps);
    [DllImport("iphlpapi.dll")]
    public static extern uint GetInterfaceSupportedTimestampCapabilities(ref ulong luid, out Caps caps);
}
'@
}
foreach ($nic in Get-NetAdapter -Name $Name) {
    [uint64]$luid = 0
    $caps = [EchoTx+Caps]::new()
    if ([EchoTx]::ConvertInterfaceIndexToLuid($nic.ifIndex, [ref]$luid)) {
        throw "Unable to identify adapter $($nic.Name)"
    }
    foreach ($query in 'active','supported') {
        $code = if ($query -eq 'active') {
            [EchoTx]::GetInterfaceActiveTimestampCapabilities([ref]$luid, [ref]$caps)
        } else {
            [EchoTx]::GetInterfaceSupportedTimestampCapabilities([ref]$luid, [ref]$caps)
        }
        [pscustomobject]@{
            Name = $nic.Name
            Query = $query
            Status = $code
            HardwareTx = if (-not $code) { [bool]$caps.HwTx }
            HardwareTaggedTx = if (-not $code) { [bool]$caps.HwTaggedTx }
            SoftwareTx = if (-not $code) { [bool]$caps.SwTx }
            SoftwareTaggedTx = if (-not $code) { [bool]$caps.SwTaggedTx }
        }
    }
}
