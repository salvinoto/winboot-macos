$ErrorActionPreference = 'Stop'
$key = 'SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$name = 'ExcludeWUDriversInQualityUpdate'

# The live registry and the Local Group Policy Editor have separate stores.
# Set the live value even if this edition has no local GPO implementation.
[Microsoft.Win32.Registry]::SetValue("HKEY_LOCAL_MACHINE\$key", $name, 1, 'DWord')
"$(Get-Date -Format s) Set $name in the machine registry."

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

public static class WinBootPolicy
{
    // gpedit.h, in COM vtable order through GetRegistryKey. The CLR maps
    // failing HRESULTs to exceptions. Unused slots are never called.
    [ComImport, Guid("EA502723-A23D-11D1-A7D3-0000F87571E3")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IGroupPolicyObject
    {
        void New();
        void OpenDSGPO();
        void OpenLocalMachineGPO(uint flags);
        void OpenRemoteMachineGPO();
        void Save(bool machine, bool add, ref Guid extension, ref Guid editor);
        void Delete();
        void GetName();
        void GetDisplayName();
        void SetDisplayName();
        void GetPath();
        void GetDSPath();
        void GetFileSysPath();
        void GetRegistryKey(uint section, out IntPtr key);
    }

    public static void Enable(string path, string name)
    {
        var clsid = new Guid("EA502722-A23D-11D1-A7D3-0000F87571E3");
        var policy = (IGroupPolicyObject)Activator.CreateInstance(Type.GetTypeFromCLSID(clsid, true));
        try
        {
            policy.OpenLocalMachineGPO(1); // GPO_OPEN_LOAD_REGISTRY
            IntPtr handle;
            policy.GetRegistryKey(2, out handle); // GPO_SECTION_MACHINE
            using (var root = RegistryKey.FromHandle(new SafeRegistryHandle(handle, true)))
            using (var key = root.CreateSubKey(path))
            {
                if (Object.Equals(key.GetValue(name), 1)) return;
                key.SetValue(name, 1, RegistryValueKind.DWord);
            }
            // REGISTRY_EXTENSION_GUID and CLSID_GPESnapIn. Save updates the
            // GPO revision and preserves other administrative templates.
            var registry = new Guid("35378EAC-683F-11D2-A89A-00C04FBBCFA2");
            var editor = new Guid("8FC0B734-A0E1-11D1-A7D3-0000F87571E3");
            policy.Save(true, true, ref registry, ref editor);
        }
        finally { Marshal.FinalReleaseComObject(policy); }
    }
}
'@
[WinBootPolicy]::Enable($key, $name)
"$(Get-Date -Format s) Local computer policy enabled for $name."
