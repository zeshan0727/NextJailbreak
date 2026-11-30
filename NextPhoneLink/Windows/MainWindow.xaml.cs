using System.ComponentModel;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
namespace NextPhoneLink;
public partial class MainWindow : Window
{
    private LinkStore? store;
    private LinkServer? server;
    private ReceiveFolder? receiveFolder;
    private AiReview? ai;
    private bool reviewing,usbEnabled,folderSyncEnabled,folderScanRunning,autoAiRunning;
    private string? folderSyncFlag;
    private DateTime nextFolderScan=DateTime.MinValue,nextAiCheck=DateTime.MinValue;
    private readonly Dictionary<string,DateTime> aiRetry=new();
    private readonly CancellationTokenSource automationStop=new();
    private bool autoSaveRunning;
    private System.Windows.Forms.NotifyIcon? tray;
    private readonly HashSet<string> receivedSeen=new();
    private bool receiptBaseline;
    private string? lastSignalStamp;
    private DateTime nextSignal=DateTime.MinValue;
    private FileRow[] previousRows=Array.Empty<FileRow>();
    private DateTime nextAutoSave=DateTime.MinValue;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
    private string? editing;
    private bool refreshing, ready, closing;
    public MainWindow() { InitializeComponent(); }
    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        try {
            string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NextPhoneLink");
            Directory.CreateDirectory(folder); store = new LinkStore(Path.Combine(folder, "items.json"));
            server = new LinkServer(folder, store);
            receiveFolder=new ReceiveFolder(Path.Combine(folder,"receive-folder.json"));
            ai=new AiReview(Path.Combine(folder,"ai-settings.json"));
            if(!string.IsNullOrEmpty(ai.ApiKey)||File.Exists(Path.Combine(folder,"ai-settings.json")))Footer.Text=ai.CredentialStatus;
            folderSyncFlag=Path.Combine(folder,"folder-sync.enabled");folderSyncEnabled=File.Exists(folderSyncFlag);
            UpdateReceivePath();
            store.Changed += () => Dispatcher.BeginInvoke(new Action(RefreshItems));
            RefreshItems(); LoadAddresses(); await server.StartBluetooth();
            tray=new System.Windows.Forms.NotifyIcon{Icon=System.Drawing.SystemIcons.Information,Text="Next Phone Link",Visible=true};
            tray.DoubleClick+=(_,_)=>Dispatcher.BeginInvoke(new Action(()=>{WindowState=WindowState.Normal;Activate();}));
            ready = true; CopyPair.IsEnabled = true; Status.Text = "Ready · waiting for iPhone";
            timer.Tick += (_, _) => { UpdateStatus(); RefreshFiles(); TryAutoSave(); TryFolderSync(); TryAutoAI(); }; RefreshFiles(); TryAutoSave(); timer.Start();
        } catch (Exception ex) { Status.Text = "Unable to start"; Footer.Text = ex.Message; }
    }
    private void UpdateStatus() {
        if (!ready || server == null) return;
        var contact = server.LastContact;
        Status.Text = contact is null ? "Ready · waiting for iPhone" : (DateTime.UtcNow - contact.Value).TotalSeconds < 6 ? "Connected · " + server.Transport : "Idle · waiting for iPhone sync";
        ConnectionDot.Fill=new System.Windows.Media.SolidColorBrush(Status.Text.StartsWith("Connected")?System.Windows.Media.Color.FromRgb(22,134,90):System.Windows.Media.Color.FromRgb(211,155,64));
        AutomationStatus.Text=(ai?.Config.AutoReview==true?"Automatic AI review enabled":"Automatic AI review off")+"  ·  "+(string.IsNullOrEmpty(ai?.ApiKey)?"API not configured":"API key saved")+(folderSyncEnabled?"  ·  Live folder sync enabled":"");
        LastSync.Text = (contact is null ? "No sync yet" : "Last sync " + contact.Value.ToLocalTime().ToString("T")) + " · " + server.BluetoothStatus + "\n" + server.WiFiStatus + " · " + server.UsbStatus;
    }
    private void LoadAddresses() { var old = Addresses.SelectedItem as string; var ips = LinkServer.Addresses(); Addresses.ItemsSource = ips; Addresses.SelectedItem = ips.Contains(old) ? old : ips.FirstOrDefault(); }
    private async void ToggleUSB(object sender,RoutedEventArgs e){
        if(server==null)return;
        UsbButton.IsEnabled=false;
        try{
            if(usbEnabled){await server.StopUsb();usbEnabled=false;UsbButton.Content="Enable USB";}
            else {
                if(MessageBox.Show(this,"Use only an authorized USB data connection. Apple Devices or iTunes driver must already be installed. Continue?","USB connection",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
                server.StartUsb();usbEnabled=true;UsbButton.Content="Disable USB";Footer.Text="Connect the trusted iPhone and select USB in Next Phone Link.";
            }
        }catch(Exception ex){Footer.Text=ex.Message;}
        finally{UsbButton.IsEnabled=true;}
    }
    private async void EnableWiFi(object sender, RoutedEventArgs e) {
        if(server==null || WifiButton.IsEnabled==false)return;
        WifiButton.IsEnabled=false;
        try { await server.Start(); Footer.Text="Wi-Fi enabled. Only use on a network where this is authorized."; }
        catch(Exception ex) { Footer.Text=ex.Message; }
    }
    private void RefreshAddresses(object sender, RoutedEventArgs e) => LoadAddresses();
    private void CopyCode(object sender, RoutedEventArgs e) {
        if (server == null) return; var ip = Addresses.SelectedItem as string ?? "127.0.0.1";
        try { Clipboard.SetText(server.PairingCode(ip)); Footer.Text = "Pairing code copied. Transfer it privately to your iPhone; it grants access to shared items."; }
        catch (Exception ex) { Footer.Text = ex.Message; }
    }
    private void RefreshFiles() {
        if(server==null)return;
        try {
            var all=server.Files.Rows();
            if(DateTime.UtcNow>=nextSignal){
                nextSignal=DateTime.UtcNow.AddSeconds(2);
                var stamp=string.Join("|",all.Where(x=>x.Direction=="To iPhone"||x.Available).OrderBy(x=>x.Id).Select(x=>x.Id+":"+x.Name))+":"+
                    string.Join("|",store?.Snapshot().Select(x=>x.Id+":"+x.Revision+":"+x.Author)??Enumerable.Empty<string>());
                if(lastSignalStamp!=null&&lastSignalStamp!=stamp)_=server.SignalBluetoothChange();
                lastSignalStamp=stamp;
            }
            var completed=all.Where(r=>r.Direction=="From iPhone"&&r.Available).ToArray();
            foreach(var row in completed)if(receivedSeen.Add(row.Id)&&receiptBaseline){
                tray?.ShowBalloonTip(4000,"File received from iPhone",row.Name,System.Windows.Forms.ToolTipIcon.Info);
                Footer.Text="Received · "+row.Name;
            }
            receiptBaseline=true;
            var rows=server.Files.LiveRows(receiveFolder?.Folder);
            if(previousRows.SequenceEqual(rows))return;
            previousRows=rows;var selected=(FileRows.SelectedItem as FileRow)?.Id;
            FileRows.ItemsSource=rows;FileRows.SelectedItem=rows.FirstOrDefault(r=>r.Id==selected);FileCount.Text=$"{rows.Length} files · Drop files here";
        }catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void OpenSelectedFile(object sender,System.Windows.Input.MouseButtonEventArgs e){
        if(FileRows.SelectedItem is not FileRow row||row.SavedPath==null||!File.Exists(row.SavedPath))return;
        try{System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=row.SavedPath,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void FilesDragOver(object sender,System.Windows.DragEventArgs e){
        e.Effects=e.Data.GetDataPresent(System.Windows.DataFormats.FileDrop)?System.Windows.DragDropEffects.Copy:System.Windows.DragDropEffects.None;
        DropArea.BorderBrush=e.Effects==System.Windows.DragDropEffects.Copy?System.Windows.Media.Brushes.RoyalBlue:System.Windows.Media.Brushes.Transparent;e.Handled=true;
    }
    private void FilesDragLeave(object sender,System.Windows.DragEventArgs e){DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;}
    private async void FilesDrop(object sender,System.Windows.DragEventArgs e){
        DropArea.BorderBrush=System.Windows.Media.Brushes.Transparent;e.Handled=true;
        if(e.Data.GetData(System.Windows.DataFormats.FileDrop) is string[] paths)await QueueFiles(paths);
    }
    private async Task QueueFiles(string[] paths){
        if(server==null)return;
        var hub=server.Files;int count=0;var errors=new List<string>();
        await Task.Run(()=>{foreach(var path in paths.Distinct(StringComparer.OrdinalIgnoreCase)){
            try{if(!File.Exists(path))throw new IOException("Choose files, not folders.");hub.Add(path);count++;}
            catch(Exception ex){errors.Add(Path.GetFileName(path)+": "+ex.Message);}
        }});
        Footer.Text=$"{count} file(s) queued."+(errors.Count==0?"":" "+string.Join(" · ",errors.Take(3)));RefreshFiles();
    }
    private async void SendFiles(object sender,RoutedEventArgs e) {
        if(server==null)return;var dialog=new Microsoft.Win32.OpenFileDialog{Multiselect=true,Title="Choose files to send to iPhone"};
        if(dialog.ShowDialog()!=true)return;
        await QueueFiles(dialog.FileNames);
    }
    private void UpdateReceivePath(){
        if(receiveFolder==null)return;
        ReceivePath.Text=receiveFolder.Folder is string path?(folderSyncEnabled?"Live sync folder: ":"Automatically save to: ")+path:"Choose receive folder in Settings to enable automatic saving.";
        ReceivePath.ToolTip=receiveFolder.Folder??receiveFolder.SettingsError??"No receive folder selected.";
    }
    private void OpenSettings(object sender,RoutedEventArgs e){
        if(receiveFolder==null)return;
        var settings=new Window{Title="Next Phone Link · Settings",Owner=this,Width=560,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize,Background=System.Windows.Media.Brushes.White};
        var panel=new StackPanel{Margin=new Thickness(24)};
        panel.Children.Add(new TextBlock{Text="Received files",FontSize=22,FontWeight=FontWeights.SemiBold,Margin=new Thickness(0,0,0,10)});
        panel.Children.Add(new TextBlock{Text="Files and scanned PDFs received from your iPhone are automatically saved to the folder you choose. Existing files are never overwritten.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,14)});
        var path=new TextBox{Text=receiveFolder.Folder??"",IsReadOnly=true,TextWrapping=TextWrapping.Wrap,Padding=new Thickness(8),Margin=new Thickness(0,0,0,12)};
        panel.Children.Add(path);
        var choose=new Button{Content="Choose folder…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left};
        panel.Children.Add(choose);
        var info=new TextBlock{Text="",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,12,0,12)};
        panel.Children.Add(info);
        choose.Click+=(_,_)=>{
            var dialog=new Microsoft.Win32.OpenFolderDialog{Title="Choose automatic receive folder",Multiselect=false};
            if(receiveFolder.Folder is string old && Directory.Exists(old))dialog.InitialDirectory=old;
            if(dialog.ShowDialog(settings)!=true)return;
            try{receiveFolder.Set(dialog.FolderName);path.Text=receiveFolder.Folder;info.Text="Saved. Completed incoming files will be exported automatically.";UpdateReceivePath();nextAutoSave=DateTime.MinValue;TryAutoSave();}
            catch(Exception ex){info.Text=ex.Message;}
        };
        var live=new CheckBox{Content="Live two-way folder sync",IsChecked=folderSyncEnabled,Margin=new Thickness(0,8,0,10)};
        panel.Children.Add(live);
        live.Checked+=(_,_)=>{
            if(receiveFolder.Folder==null){live.IsChecked=false;info.Text="Choose a dedicated sync folder first.";return;}
            if(MessageBox.Show(settings,"All eligible files in this selected folder, including existing files, will be shared with your paired iPhone. Use only a dedicated, authorized folder. Enable live sync?","Enable folder sync",MessageBoxButton.YesNo)!=MessageBoxResult.Yes){live.IsChecked=false;return;}
            try{File.WriteAllText(folderSyncFlag!,"enabled");folderSyncEnabled=true;UpdateReceivePath();}
            catch(Exception ex){live.IsChecked=false;info.Text=ex.Message;}
        };
        live.Unchecked+=(_,_)=>{try{File.Delete(folderSyncFlag!);folderSyncEnabled=false;UpdateReceivePath();}catch(Exception ex){info.Text=ex.Message;}};
        var aiButton=new Button{Content="AI API settings…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,12)};
        aiButton.Click+=(_,_)=>ConfigureAI(settings);panel.Children.Add(aiButton);
        var done=new Button{Content="Done",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Right,IsDefault=true};
        done.Click+=(_,_)=>settings.Close();panel.Children.Add(done);settings.Content=panel;settings.ShowDialog();
    }
    private void ConfigureAI(Window owner){
        if(ai==null)return;
        var dialog=new Window{Title="AI API settings",Owner=owner,Width=560,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
        var panel=new StackPanel{Margin=new Thickness(22)};
        panel.Children.Add(new TextBlock{Text="Use a company-approved, OpenAI Responses-compatible HTTPS API. The API key is encrypted using Windows user protection. Enable automatic review only for documents you are authorized to submit to this provider.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        TextBox Field(string label,string value){panel.Children.Add(new TextBlock{Text=label});var box=new TextBox{Text=value,Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(box);return box;}
        var endpoint=Field("Full API endpoint",ai.Config.Endpoint);var model=Field("Model",ai.Config.Model);
        panel.Children.Add(new TextBlock{Text=string.IsNullOrEmpty(ai.ApiKey)?"API key (not saved)":"API key ✓ Stored securely — replace only if needed",FontWeight=FontWeights.SemiBold});var key=new PasswordBox{Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(key);
        panel.Children.Add(new TextBlock{Text=ai.CredentialStatus+(string.IsNullOrEmpty(ai.ApiKey)?"":" · •••••••••••• (saved). Leave replacement field blank to keep it."),TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        var auto=new CheckBox{Content="Automatically review and rename files (no per-file prompts)",IsChecked=ai.Config.AutoReview,Margin=new Thickness(0,0,0,12)};panel.Children.Add(auto);
        var message=new TextBlock{TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,10)};panel.Children.Add(message);
        var save=new Button{Content="Apply",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right};
        save.Click+=(_,_)=>{try{ai.Configure(endpoint.Text,model.Text,key.Password,auto.IsChecked==true);Footer.Text=ai.CredentialStatus;dialog.DialogResult=true;}catch(Exception ex){message.Text=ex.Message;}};
        panel.Children.Add(save);dialog.Content=panel;dialog.ShowDialog();
    }
    private async void ReviewFile(object sender,RoutedEventArgs e){
        if(reviewing||autoAiRunning||server==null||ai==null||FileRows.SelectedItem is not FileRow row)return;
        try{
            if(row.Id.StartsWith("local:")){Footer.Text="Enable live folder sync and allow the file to be queued first.";return;}
            var source=server.Files.ReviewSource(row.Id);
            if(string.IsNullOrEmpty(ai.ApiKey)){ConfigureAI(this);if(string.IsNullOrEmpty(ai.ApiKey))return;}
            if(MessageBox.Show(this,"Send the selected document or extracted text to the configured AI provider?\n"+ai.Config.Endpoint+"\nOnly proceed if authorized to share this file.","Confirm AI review",MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return;
            reviewing=true;Footer.Text="Reviewing "+source.Name+"…";
            var suggested=await ai.Suggest(source.Path,source.Name,CancellationToken.None);
            ShowRename(row.Id,source.Name,suggested);
        }catch(Exception ex){Footer.Text=ex.Message;}finally{reviewing=false;}
    }
    private void RenameFile(object sender,RoutedEventArgs e){
        if(server==null||FileRows.SelectedItem is not FileRow row)return;
        try{var source=server.Files.ReviewSource(row.Id);ShowRename(row.Id,source.Name,source.Name);}catch(Exception ex){Footer.Text=ex.Message;}
    }
    private void ShowRename(string id,string original,string proposed){
        if(server==null)return;
        var dialog=new Window{Owner=this,Title="Approve filename",Width=570,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
        var panel=new StackPanel{Margin=new Thickness(22)};
        panel.Children.Add(new TextBlock{Text="Current: "+original,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        panel.Children.Add(new TextBlock{Text="Proposed filename (editable)"});
        var name=new TextBox{Text=proposed,Padding=new Thickness(8),Margin=new Thickness(0,6,0,12)};panel.Children.Add(name);
        var info=new TextBlock{Text="Approve to rename the saved file and sync the name to the iPhone.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)};panel.Children.Add(info);
        var approve=new Button{Content="Rename and sync",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right};
        approve.Click+=(_,_)=>{try{var actual=server.Files.RenameReceived(id,name.Text);Footer.Text="Renamed to "+actual+" · iPhone sync on next connection.";RefreshFiles();dialog.DialogResult=true;}catch(Exception ex){info.Text=ex.Message;}};
        panel.Children.Add(approve);dialog.Content=panel;dialog.ShowDialog();
    }
    private void OpenReceiveFolder(object sender,RoutedEventArgs e){
        if(receiveFolder?.Folder is not string path){OpenSettings(sender,e);return;}
        try{if(!Directory.Exists(path))throw new DirectoryNotFoundException("Receive folder unavailable. Update Settings.");System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo{FileName=path,UseShellExecute=true});}
        catch(Exception ex){Footer.Text=ex.Message;}
    }
    private async void TryFolderSync(){
        if(closing||server==null||!folderSyncEnabled||folderScanRunning||receiveFolder?.Folder is not string path||DateTime.UtcNow<nextFolderScan)return;
        folderScanRunning=true;nextFolderScan=DateTime.UtcNow.AddSeconds(3);
        try{var hub=server.Files;await Task.Run(()=>hub.ScanFolder(path));}
        catch(Exception ex){Footer.Text="Folder sync: "+ex.Message;}
        finally{folderScanRunning=false;}
    }
    private async void TryAutoAI(){
        if(closing||server==null||ai==null||reviewing||autoAiRunning||!ai.Config.AutoReview||string.IsNullOrWhiteSpace(ai.ApiKey)||DateTime.UtcNow<nextAiCheck)return;
        autoAiRunning=true;nextAiCheck=DateTime.UtcNow.AddSeconds(3);
        try{
            var hub=server.Files;var pending=await Task.Run(()=>hub.PendingAi());
            foreach(var entry in pending){
                if(closing||!ai.Config.AutoReview)break;
                if(aiRetry.TryGetValue(entry.Id,out var retry)&&DateTime.UtcNow<retry)continue;
                if(!AiReview.Supports(entry.Name,new FileInfo(entry.Path).Length)){hub.MarkAiReviewed(entry.Id);continue;}
                try{
                    var suggestion=await ai.Suggest(entry.Path,entry.Name,automationStop.Token);
                    if(!closing&&ai.Config.AutoReview)await Task.Run(()=>hub.RenameReceived(entry.Id,suggestion));
                    aiRetry.Remove(entry.Id);
                }catch(OperationCanceledException){break;}
                catch(Exception ex){aiRetry[entry.Id]=DateTime.UtcNow.AddMinutes(10);Footer.Text="AI review deferred: "+ex.Message;}
                break;
            }
        }catch(Exception ex){Footer.Text="Automatic AI review: "+ex.Message;}
        finally{autoAiRunning=false;}
    }
    private async void TryAutoSave(){
        if(closing||server==null||receiveFolder?.Folder is not string path||autoSaveRunning||DateTime.UtcNow<nextAutoSave)return;
        autoSaveRunning=true;nextAutoSave=DateTime.UtcNow.AddSeconds(2);
        try{
            var hub=server.Files;var result=await Task.Run(()=>hub.AutoSaveCompleted(path,folderSyncEnabled));
            if(result.Error!=null){Footer.Text="Automatic save failed: "+result.Error;nextAutoSave=DateTime.UtcNow.AddSeconds(10);}
            else if(result.Saved>0)Footer.Text=$"{result.Saved} received file(s) saved automatically.";
            RefreshFiles();
        }catch(Exception ex){Footer.Text="Automatic save failed: "+ex.Message;nextAutoSave=DateTime.UtcNow.AddSeconds(10);}
        finally{autoSaveRunning=false;}
    }
    private void RefreshItems() {
        if (store == null) return;
        refreshing = true;
        var items = store.Snapshot().Where(x => !x.Deleted).OrderByDescending(x => x.Revision).ThenBy(x => x.Id).ToArray();
        Items.ItemsSource = items; Items.SelectedItem = items.FirstOrDefault(x => x.Id == editing);
        ItemCount.Text = $"Shared items · {items.Length}"; refreshing = false;
        if (editing != null && Items.SelectedItem == null) { ResetEditor(); Footer.Text = "Selected item was deleted on the other device."; }
    }
    private void SelectItem(object sender, SelectionChangedEventArgs e) {
        if (refreshing || Items.SelectedItem is not LinkItem item) return;
        editing = item.Id; Draft.Text = item.Text; EditorTitle.Text = "Edit shared item"; SaveButton.Content = "Save changes"; DeleteButton.IsEnabled = true;
    }
    private void ResetEditor() { editing = null; Items.SelectedItem = null; Draft.Text = ""; EditorTitle.Text = "New shared item"; SaveButton.Content = "Add item"; DeleteButton.IsEnabled = false; }
    private void NewItem(object sender, RoutedEventArgs e) => ResetEditor();
    private void DraftChanged(object sender, TextChangedEventArgs e) { if (Count != null && Draft != null) Count.Text = $"{Encoding.UTF8.GetByteCount(Draft.Text)} / 4096 bytes"; }
    private void SaveItem(object sender, RoutedEventArgs e) { if (store == null || server == null) return; try { store.Save(server.Device, editing, Draft.Text, false); ResetEditor(); Footer.Text = "Saved locally · automatically synchronized when connected."; } catch (Exception ex) { Footer.Text = ex.Message; } }
    private void DeleteItem(object sender, RoutedEventArgs e) { if (store == null || server == null || editing == null) return; try { store.Save(server.Device, editing, "", true); ResetEditor(); Footer.Text = "Deleted · change will synchronize automatically."; } catch (Exception ex) { Footer.Text = ex.Message; } }
    private async void OnClosing(object? sender, CancelEventArgs e) { if (closing) return; e.Cancel = true; closing = true; automationStop.Cancel(); timer.Stop(); if(tray!=null){tray.Visible=false;tray.Dispose();tray=null;} try { if (server != null) await server.Stop(); } catch { } finally { Close(); } }
}
