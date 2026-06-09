Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = New-Object System.Windows.Forms.Form
$form.Text = "Folder Size Viewer"
$form.Size = New-Object System.Drawing.Size(900, 650)
$form.StartPosition = "CenterScreen"
$form.MinimumSize = New-Object System.Drawing.Size(700, 500)

# --- 上部パネル ---
$topPanel = New-Object System.Windows.Forms.Panel
$topPanel.Dock = "Top"
$topPanel.Height = 50

$lblDrive = New-Object System.Windows.Forms.Label
$lblDrive.Text = "ドライブ:"
$lblDrive.Location = New-Object System.Drawing.Point(10, 15)
$lblDrive.AutoSize = $true

$cboDrive = New-Object System.Windows.Forms.ComboBox
$cboDrive.Location = New-Object System.Drawing.Point(70, 12)
$cboDrive.Width = 110
$cboDrive.DropDownStyle = "DropDownList"
[System.IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady } | ForEach-Object {
    $cboDrive.Items.Add($_.Name) | Out-Null
}
if ($cboDrive.Items.Count -gt 0) { $cboDrive.SelectedIndex = 0 }

$btnScan = New-Object System.Windows.Forms.Button
$btnScan.Text = "スキャン"
$btnScan.Location = New-Object System.Drawing.Point(195, 10)
$btnScan.Width = 80

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(290, 15)
$lblStatus.AutoSize = $true
$lblStatus.ForeColor = [System.Drawing.Color]::Gray

$topPanel.Controls.AddRange(@($lblDrive, $cboDrive, $btnScan, $lblStatus))

# --- ListView ---
$listView = New-Object System.Windows.Forms.ListView
$listView.Dock = "Fill"
$listView.View = "Details"
$listView.FullRowSelect = $true
$listView.GridLines = $true
$listView.Font = New-Object System.Drawing.Font("Consolas", 10)

$listView.Columns.Add("フォルダ",      400) | Out-Null
$listView.Columns.Add("サイズ",        130) | Out-Null
$listView.Columns.Add("ファイル数",    100) | Out-Null
$listView.Columns.Add("割合",          100) | Out-Null

# --- ステータスバー ---
$statusBar   = New-Object System.Windows.Forms.StatusStrip
$statusLabel = New-Object System.Windows.Forms.ToolStripStatusLabel
$statusLabel.Text = "ドライブを選択して「スキャン」をクリックしてください"
$statusBar.Items.Add($statusLabel) | Out-Null

$form.Controls.Add($listView)
$form.Controls.Add($topPanel)
$form.Controls.Add($statusBar)

# --- ヘルパー関数 ---
function Format-Size([long]$bytes) {
    if ($bytes -ge 1TB) { return "{0:N2} TB" -f ($bytes / 1TB) }
    if ($bytes -ge 1GB) { return "{0:N2} GB" -f ($bytes / 1GB) }
    if ($bytes -ge 1MB) { return "{0:N2} MB" -f ($bytes / 1MB) }
    if ($bytes -ge 1KB) { return "{0:N2} KB" -f ($bytes / 1KB) }
    return "$bytes B"
}

function Get-FolderInfo([string]$path) {
    $size = [long]0; $count = 0
    try {
        Get-ChildItem -Path $path -Recurse -File -Force -ErrorAction SilentlyContinue |
            ForEach-Object { $size += $_.Length; $count++ }
    } catch {}
    return @{ Size = $size; Count = $count }
}

# --- ソート ---
$script:sortCol = 1
$script:sortAsc = $false

$listView.Add_ColumnClick({
    param($s, $e)
    if ($script:sortCol -eq $e.Column) { $script:sortAsc = -not $script:sortAsc }
    else { $script:sortCol = $e.Column; $script:sortAsc = $false }

    $items = @($listView.Items | ForEach-Object { $_ })
    $sorted = switch ($script:sortCol) {
        0 { $items | Sort-Object { $_.Text }                                        -Descending:(-not $script:sortAsc) }
        1 { $items | Sort-Object { [long]$_.Tag }                                   -Descending:(-not $script:sortAsc) }
        2 { $items | Sort-Object { [int]$_.SubItems[2].Text }                       -Descending:(-not $script:sortAsc) }
        3 { $items | Sort-Object { [double]($_.SubItems[3].Text -replace '%','') }  -Descending:(-not $script:sortAsc) }
    }

    $listView.BeginUpdate()
    $listView.Items.Clear()
    $sorted | ForEach-Object { $listView.Items.Add($_) | Out-Null }
    $listView.EndUpdate()
})

# --- スキャン ---
$btnScan.Add_Click({
    $drive = $cboDrive.SelectedItem
    if (-not $drive) { return }

    $btnScan.Enabled = $false
    $listView.Items.Clear()
    $statusLabel.Text = "スキャン中..."

    $folders = Get-ChildItem -Path $drive -Directory -Force -ErrorAction SilentlyContinue
    $results = [System.Collections.Generic.List[PSCustomObject]]::new()
    $totalSize = [long]0

    foreach ($folder in $folders) {
        $lblStatus.Text = "スキャン中: $($folder.Name)"
        [System.Windows.Forms.Application]::DoEvents()

        $info = Get-FolderInfo $folder.FullName
        $results.Add([PSCustomObject]@{ Name = $folder.FullName; Size = $info.Size; Count = $info.Count })
        $totalSize += $info.Size
    }

    $listView.BeginUpdate()
    foreach ($r in $results) {
        $pct = if ($totalSize -gt 0) { [math]::Round($r.Size / $totalSize * 100, 1) } else { 0 }
        $item = New-Object System.Windows.Forms.ListViewItem($r.Name)
        $item.SubItems.Add((Format-Size $r.Size))  | Out-Null
        $item.SubItems.Add($r.Count.ToString())     | Out-Null
        $item.SubItems.Add("$pct %")               | Out-Null
        $item.Tag = $r.Size

        # 大きいフォルダを色付け
        if ($pct -ge 20) { $item.BackColor = [System.Drawing.Color]::FromArgb(255, 200, 200) }
        elseif ($pct -ge 10) { $item.BackColor = [System.Drawing.Color]::FromArgb(255, 230, 180) }

        $listView.Items.Add($item) | Out-Null
    }
    # 初期ソート: サイズ降順
    $script:sortCol = 1; $script:sortAsc = $false
    $sorted = @($listView.Items | ForEach-Object { $_ }) | Sort-Object { [long]$_.Tag } -Descending
    $listView.Items.Clear()
    $sorted | ForEach-Object { $listView.Items.Add($_) | Out-Null }
    $listView.EndUpdate()

    $lblStatus.Text = ""
    $btnScan.Enabled = $true
    $statusLabel.Text = "完了  合計: $(Format-Size $totalSize)  フォルダ数: $($results.Count)"
})

[void]$form.ShowDialog()
