param($id)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$A = [System.Windows.Automation.AutomationElement]
while ($true) {
  try {
    $c = New-Object System.Windows.Automation.PropertyCondition($A::ProcessIdProperty, [int]$id)
    foreach ($w in $A::RootElement.FindAll('Children', $c)) { $null = $w.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition).Count }
  } catch {}
  Start-Sleep -Milliseconds 300
}
