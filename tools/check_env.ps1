# فحص بيئة التطوير على Windows (للقراءة فقط، لا يثبّت شيئاً)
Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version
foreach ($t in 'git','flutter','dart','code','adb') {
  $c = Get-Command $t -ErrorAction SilentlyContinue
  if ($c) { "$t : $($c.Source)" } else { "$t : NOT FOUND" }
}
if (Get-Command flutter -ErrorAction SilentlyContinue) {
  flutter --version
  flutter doctor -v
  flutter emulators
  flutter devices
}
