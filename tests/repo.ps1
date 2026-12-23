# A fresh repository with a remote beside it, and the shell in it. Its branch is `trunk`, so a scenario
# can't take the repository it was started from for this one.
function put($name, $line) { Add-Content $name $line }
$place = Join-Path ([IO.Path]::GetTempPath()) "better-tern-test"
Set-Location ([IO.Path]::GetTempPath())
Remove-Item $place -Recurse -Force -ErrorAction SilentlyContinue
git init -q --bare -b trunk "$place/remote.git"
git init -q -b trunk "$place/work"
Set-Location "$place/work"
git config user.name test
git config user.email test@example.com
git config core.autocrlf false
git config core.hooksPath .git/hooks
foreach ($name in "one.txt", "two.txt", "three.txt") { 1..9 | Set-Content $name }
git add -A
git commit -qm "feat: start"
git remote add origin ../remote.git
git push -q -u origin trunk
Clear-Host
