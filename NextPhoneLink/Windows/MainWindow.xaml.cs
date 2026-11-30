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
    private bool reviewing,usbEnabled;
    private bool autoSaveRunning;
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
            UpdateReceivePath();
            store.Changed += () => Dispatcher.BeginInvoke(new Action(RefreshItems));
            RefreshItems(); LoadAddresses(); await server.StartBluetooth();
            ready = true; CopyPair.IsEnabled = true; Status.Text = "Ready · waiting for iPhone";
            timer.Tick += (_, _) => { UpdateStatus(); RefreshFiles(); TryAutoSave(); }; RefreshFiles(); TryAutoSave(); timer.Start();
        } catch (Exception ex) { Status.Text = "Unable to start"; Footer.Text = ex.Message; }
    }
    private void UpdateStatus() {
        if (!ready || server == null) return;
        var contact = server.LastContact;
        Status.Text = contact is null ? "Ready · waiting for iPhone" : (DateTime.UtcNow - contact.Value).TotalSeconds < 6 ? "Connected · " + server.Transport : "iPhone offline · waiting";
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
        try { var selected=(FileRows.SelectedItem as FileRow)?.Id; var rows=server.Files.Rows(); FileRows.ItemsSource=rows; FileRows.SelectedItem=rows.FirstOrDefault(r=>r.Id==selected); } catch(Exception ex){Footer.Text=ex.Message;}
    }
    private async void SendFiles(object sender,RoutedEventArgs e) {
        if(server==null)return;var dialog=new Microsoft.Win32.OpenFileDialog{Multiselect=true,Title="Choose files to send to iPhone"};
        if(dialog.ShowDialog()!=true)return;
        try { var hub=server.Files;await Task.Run(()=>{foreach(var path in dialog.FileNames)hub.Add(path);});Footer.Text="Files queued. Open Next Phone Link on your iPhone to receive.";RefreshFiles(); }
        catch(Exception ex){Footer.Text=ex.Message;RefreshFiles();}
    }
    private void UpdateReceivePath(){
        if(receiveFolder==null)return;
        ReceivePath.Text=receiveFolder.Folder is string path?"Automatically save to: "+path:"Choose receive folder in Settings to enable automatic saving.";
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
        var aiButton=new Button{Content="AI API settings…",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(0,0,0,12)};
        aiButton.Click+=(_,_)=>ConfigureAI(settings);panel.Children.Add(aiButton);
        var done=new Button{Content="Done",Padding=new Thickness(12,8,12,8),HorizontalAlignment=HorizontalAlignment.Right,IsDefault=true};
        done.Click+=(_,_)=>settings.Close();panel.Children.Add(done);settings.Content=panel;settings.ShowDialog();
    }
    private void ConfigureAI(Window owner){
        if(ai==null)return;
        var dialog=new Window{Title="AI API settings",Owner=owner,Width=560,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
        var panel=new StackPanel{Margin=new Thickness(22)};
        panel.Children.Add(new TextBlock{Text="Use a company-approved, OpenAI Responses-compatible HTTPS API. The key is kept in memory for this session only. The endpoint and model are remembered.",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,12)});
        TextBox Field(string label,string value){panel.Children.Add(new TextBlock{Text=label});var box=new TextBox{Text=value,Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(box);return box;}
        var endpoint=Field("Full API endpoint",ai.Config.Endpoint);var model=Field("Model",ai.Config.Model);
        panel.Children.Add(new TextBlock{Text="API key"});var key=new PasswordBox{Password=ai.ApiKey,Margin=new Thickness(0,4,0,12),Padding=new Thickness(7)};panel.Children.Add(key);
        var message=new TextBlock{TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,0,0,10)};panel.Children.Add(message);
        var save=new Button{Content="Apply",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right};
        save.Click+=(_,_)=>{try{ai.Configure(endpoint.Text,model.Text,key.Password);dialog.DialogResult=true;}catch(Exception ex){message.Text=ex.Message;}};
        panel.Children.Add(save);dialog.Content=panel;dialog.ShowDialog();
    }
    private async void ReviewFile(object sender,RoutedEventArgs e){
        if(reviewing||server==null||ai==null||FileRows.SelectedItem is not FileRow row)return;
        try{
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
    private async void TryAutoSave(){
        if(closing||server==null||receiveFolder?.Folder is not string path||autoSaveRunning||DateTime.UtcNow<nextAutoSave)return;
        autoSaveRunning=true;nextAutoSave=DateTime.UtcNow.AddSeconds(2);
        try{
            var hub=server.Files;var result=await Task.Run(()=>hub.AutoSaveCompleted(path));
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
    private async void OnClosing(object? sender, CancelEventArgs e) { if (closing) return; e.Cancel = true; closing = true; timer.Stop(); try { if (server != null) await server.Stop(); } catch { } finally { Close(); } }
}
