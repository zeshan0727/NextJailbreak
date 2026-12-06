using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.IO;
using System.Diagnostics;

namespace NextPhoneLink;

// Separate, transparent, phone-sized window. Optional locally authorized input; no artificial
// notch overlay, no large desktop canvas. Capture stays in memory.
internal sealed class PhonePreviewWindow : Window
{
    private readonly ImageBrush image=new(){Stretch=Stretch.Fill};
    private readonly Rectangle display=new(){RadiusX=25,RadiusY=25,Fill=Brushes.Black};
    private readonly Border handset;
    private readonly TextBlock placeholder=new(){Text="Connecting USB…",Foreground=Brushes.White,FontSize=14,TextWrapping=TextWrapping.Wrap,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(20)};
    private readonly MenuItem copyItem;
    private readonly MenuItem statusItem;
    private readonly Action copy;
    private readonly Viewbox frame=new(){Stretch=Stretch.Uniform};
    private readonly Grid surface=new(){Width=340,Height=738};
    private double ratio=2556d/1179d;
    private string status="Connecting USB…";
    private readonly MenuItem controlItem;
    private readonly MenuItem controlStatus;
    private PhoneControl? control;
    private NativeHidWindow? native;
    private Point? nativeLast;
    private Point? nativeDown;
    private bool nativeDragging;
    private long nativeDownAt;
    private readonly CancellationTokenSource controlLifetime=new();
    private readonly SemaphoreSlim inputGate=new(1,1);
    private readonly System.Windows.Threading.DispatcherTimer heartbeat=new(){Interval=TimeSpan.FromSeconds(4)};
    private bool enabling,stopping;
    private Point? touchStart;
    private long touchBegan,frameAt;
    private bool TouchReady=>control?.Paired==true&&!stopping&&image.ImageSource is BitmapSource b&&b.PixelHeight>b.PixelWidth&&Math.Abs((double)b.PixelWidth/b.PixelHeight-control.Width/control.Height)<0.06&&Stopwatch.GetElapsedTime(frameAt).TotalSeconds<2;

    public PhonePreviewWindow(Action copy,Action? retryLive=null)
    {
        this.copy=copy;
        Title="Next Phone Link · iPhone";
        WindowStyle=WindowStyle.None;AllowsTransparency=true;Background=Brushes.Transparent;
        ResizeMode=ResizeMode.NoResize;ShowInTaskbar=true;
        WindowStartupLocation=WindowStartupLocation.CenterScreen;
        var area=SystemParameters.WorkArea;
        Height=Math.Min(790,area.Height*0.93);
        Width=Height/ratio+16;
        MinHeight=280;MinWidth=140;
        handset=new Border{CornerRadius=new CornerRadius(34),BorderThickness=new Thickness(2),BorderBrush=new SolidColorBrush(Color.FromRgb(108,119,135)),Background=new SolidColorBrush(Color.FromRgb(14,16,20)),Padding=new Thickness(7)};
        var screen=new Grid();
        screen.Children.Add(display);screen.Children.Add(placeholder);
        // Controls remain outside the captured content, in a compact overlay.
        var controls=new Border{Background=new SolidColorBrush(Color.FromArgb(225,22,26,35)),CornerRadius=new CornerRadius(0,0,12,12),HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Top,Margin=new Thickness(0,0,9,0),Padding=new Thickness(3)};
        var buttons=new StackPanel{Orientation=Orientation.Horizontal};controls.Child=buttons;
        Button Make(string label,string tip,Action act){
            var button=new Button{Content=label,ToolTip=tip,Width=29,Height=29,Margin=new Thickness(1),Padding=new Thickness(0),Background=Brushes.Transparent,BorderThickness=new Thickness(0),Foreground=Brushes.White,FontSize=15,Cursor=Cursors.Hand,Focusable=false};
            button.Click+=(_,_)=>act();buttons.Children.Add(button);return button;
        }
        Make("▢","Copy screenshot (Ctrl+C)",()=>copy());
        Make("−","Minimize",()=>WindowState=WindowState.Minimized);
        Make("×","Close preview",()=>Close());
        screen.Children.Add(controls);
        handset.Child=screen;surface.Children.Add(handset);
        frame.Child=surface;Content=frame;
        // Bilinear sampling avoids costly high-quality resampling on every live frame.
        RenderOptions.SetBitmapScalingMode(display,BitmapScalingMode.Linear);
        var menu=new ContextMenu();
        statusItem=new MenuItem{Header=status,IsEnabled=false};menu.Items.Add(statusItem);menu.Items.Add(new Separator());
        copyItem=new MenuItem{Header="Copy screenshot    Ctrl+C",IsEnabled=false};copyItem.Click+=(_,_)=>copy();menu.Items.Add(copyItem);
        MenuItem Add(string label,Action action){var item=new MenuItem{Header=label};item.Click+=(_,_)=>action();menu.Items.Add(item);return item;}
        if(retryLive!=null)Add("Check for live USB broadcast now",retryLive);
        Add("Native Bluetooth mouse / keyboard",()=>_ = OpenNative());
        controlItem=Add("Enable legacy touch control",()=>_ = ToggleControl());
        controlStatus=new MenuItem{Header="Touch off",IsEnabled=false};menu.Items.Add(controlStatus);
        menu.Items.Add(new Separator());
        Add("Increase size    +",()=>ScaleWindow(1.15));Add("Decrease size    −",()=>ScaleWindow(1/1.15));Add("Fit to screen",()=>ResizeTo(Math.Min(790,SystemParameters.WorkArea.Height*0.93)));
        var pin=Add("Always on top",()=>{});pin.IsCheckable=true;pin.Checked+=(_,_)=>Topmost=true;pin.Unchecked+=(_,_)=>Topmost=false;
        Add("Minimize",()=>WindowState=WindowState.Minimized);Add("Close",()=>Close());
        surface.ContextMenu=menu;
        surface.MouseLeftButtonDown+=(_,e)=>{if(e.ButtonState==MouseButtonState.Pressed&&e.OriginalSource is not Button&&!(e.OriginalSource==display&&(control!=null||native?.Armed==true))){try{DragMove();}catch(InvalidOperationException){}}};
        surface.MouseWheel+=(_,e)=>{if((control!=null||native?.Armed==true)&&!Keyboard.Modifiers.HasFlag(ModifierKeys.Control))return;ScaleWindow(e.Delta>0?1.10:1/1.10);e.Handled=true;};
        display.MouseEnter+=(_,e)=>nativeLast=e.GetPosition(display);
        display.MouseLeave+=(_,_)=>{nativeLast=null;if(!nativeDragging)native?.PauseMirror();};
        display.MouseMove+=(_,e)=>{
            if(native?.Armed!=true||!IsActive)return;
            var p=e.GetPosition(display);
            if(nativeDown is Point start&&!nativeDragging&&(p-start).Length>5){nativeDragging=true;native.SetButton(true);}
            if(nativeLast is Point old)native.Move(p.X-old.X,p.Y-old.Y);
            nativeLast=p;
        };
        display.MouseLeftButtonDown+=(_,e)=>{
            if(native?.Armed==true){e.Handled=true;nativeDown=e.GetPosition(display);nativeDownAt=Stopwatch.GetTimestamp();nativeDragging=false;nativeLast=nativeDown;display.CaptureMouse();return;}
            if(control==null)return;e.Handled=true;
            if(!TouchReady){controlStatus.Header="Touch paused · waiting for fresh portrait frame";return;}
            if(inputGate.CurrentCount==0)return;
            touchStart=Position(e.GetPosition(display));touchBegan=Stopwatch.GetTimestamp();display.CaptureMouse();
        };
        display.MouseLeftButtonUp+=async(_,e)=>{
            if(nativeDown!=null){e.Handled=true;bool drag=nativeDragging;nativeDown=null;nativeDragging=false;
                if(drag)native?.SetButton(false);else if(native?.Armed==true)await native.MirrorClick();
                display.ReleaseMouseCapture();return;}
            if(control==null)return;e.Handled=true;
            var start=touchStart;touchStart=null;display.ReleaseMouseCapture();
            if(start is not Point a||!TouchReady)return;
            var b=Position(e.GetPosition(display));if(b is not Point end)return;
            var ms=(int)Stopwatch.GetElapsedTime(touchBegan).TotalMilliseconds;
            await SendTouch(a,end,Math.Clamp(ms,60,1000));
        };
        display.LostMouseCapture+=(_,_)=>{touchStart=null;nativeDown=null;nativeDragging=false;native?.PauseMirror();};
        display.MouseWheel+=async(_,e)=>{
            if(Keyboard.Modifiers.HasFlag(ModifierKeys.Control))return;
            if(native?.Armed==true){e.Handled=true;native.Scroll(e.Delta);return;}
            if(control==null)return;e.Handled=true;
            if(!TouchReady||Position(e.GetPosition(display)) is not Point a)return;
            await SendTouch(a,new Point(a.X,Math.Clamp(a.Y+(e.Delta>0?0.28:-0.28),0.02,0.98)),220);
        };
        heartbeat.Tick+=async(_,_)=>{
            if(control==null||stopping||!await inputGate.WaitAsync(0))return;
            try{await control.Ping(controlLifetime.Token);}
            catch(Exception ex){controlStatus.Header=ex.Message;_ = StopControl();}
            finally{inputGate.Release();}
        };
        Closed+=(_,_)=>{native?.Close();controlLifetime.Cancel();_ = StopControl();};
        Deactivated+=(_,_)=>{nativeDown=null;nativeDragging=false;nativeLast=null;native?.PauseMirror();};
        StateChanged+=(_,_)=>{if(WindowState==WindowState.Minimized){native?.PauseMirror();touchStart=null;display.ReleaseMouseCapture();}};
        PreviewKeyDown+=(_,e)=>{
            if(e.Key==Key.Escape){Close();e.Handled=true;}
            else if(e.Key==Key.C&&Keyboard.Modifiers.HasFlag(ModifierKeys.Control)){if(copyItem.IsEnabled)copy();e.Handled=true;}
            else if(e.Key==Key.Add||e.Key==Key.OemPlus){ScaleWindow(1.15);e.Handled=true;}
            else if(e.Key==Key.Subtract||e.Key==Key.OemMinus){ScaleWindow(1/1.15);e.Handled=true;}
        };
    }
    private Point? Position(Point p){
        if(display.ActualWidth<=0||display.ActualHeight<=0)return null;
        double x=p.X/display.ActualWidth,y=p.Y/display.ActualHeight;
        if(x<0||x>1||y<0||y>1)return null;return new Point(x,y);
    }
    private async Task OpenNative(){
        if(native!=null){native.Activate();return;}
        if(control!=null)await StopControl();
        var window=new NativeHidWindow{Owner=this,WindowStartupLocation=WindowStartupLocation.CenterOwner};native=window;
        window.Closed+=(_,_)=>{if(ReferenceEquals(native,window)){native=null;nativeLast=null;}};window.Show();
    }
    private async Task ToggleControl(){
        if(native!=null){controlStatus.Header="Close native Bluetooth control before using legacy touch.";return;}
        if(enabling||stopping)return;
        if(control!=null){await StopControl();return;}
        if(image.ImageSource==null){controlStatus.Header="Start live mirroring first.";return;}
        enabling=true;controlItem.IsEnabled=false;
        PhoneControl? candidate=null;
        try{
            var ids=await UsbLink.AttachedDeviceIds(controlLifetime.Token);
            if(ids.Length!=1)throw new IOException("Connect exactly one trusted iPhone.");
            var dialog=new Window{Title="Enable iPhone touch",Owner=this,Width=390,SizeToContent=SizeToContent.Height,WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize};
            var stack=new StackPanel{Margin=new Thickness(18)};
            stack.Children.Add(new TextBlock{Text="Unlock your iPhone and tap Phone Control in the installed RootHide tweak. Enter its displayed 5-digit control PIN. This authorizes a separate 5-minute touch session.",TextWrapping=TextWrapping.Wrap});
            var pin=new PasswordBox{MaxLength=5,Margin=new Thickness(0,12,0,12)};stack.Children.Add(pin);
            var ok=new Button{Content="Enable touch",IsDefault=true,IsEnabled=false};pin.PasswordChanged+=(_,_)=>ok.IsEnabled=pin.Password.Length==5&&pin.Password.All(char.IsAsciiDigit);
            ok.Click+=(_,_)=>dialog.DialogResult=true;stack.Children.Add(ok);dialog.Content=stack;
            if(dialog.ShowDialog()!=true)return;
            candidate=new PhoneControl(ids[0],pin.Password);pin.Clear();
            await candidate.Start("uk.zeshanbarvi.nextphonelink",controlLifetime.Token);
            controlLifetime.Token.ThrowIfCancellationRequested();
            control=candidate;candidate=null;controlItem.Header="Disable touch control";controlStatus.Header="Touch enabled · verify TEST button";display.Cursor=Cursors.Hand;heartbeat.Start();
        }catch(Exception ex){controlStatus.Header="Touch: "+ex.Message;}
        finally{candidate?.Dispose();enabling=false;controlItem.IsEnabled=!controlLifetime.IsCancellationRequested;}
    }
    private async Task SendTouch(Point a,Point b,int ms){
        if(!TouchReady||!await inputGate.WaitAsync(0))return;
        try{
            var agent=control;if(agent==null||!TouchReady)return;
            await agent.Gesture(a.X,a.Y,b.X,b.Y,ms,controlLifetime.Token);
            await agent.Ping(controlLifetime.Token);
            controlStatus.Header=agent.TouchVerified?"Touch test verified on iPhone":agent.ReportsTouchVerification?"No touch delivery confirmed · TEST "+agent.TestHits:"Touch delivery unverified · install agent 0.1.7 or newer";
        }catch(PhoneControl.Rejected ex){controlStatus.Header=ex.Message;}
        catch(Exception ex){controlStatus.Header=ex.Message;_ = StopControl();}
        finally{inputGate.Release();}
    }
    private async Task StopControl(){
        if(stopping)return;stopping=true;heartbeat.Stop();touchStart=null;display.ReleaseMouseCapture();
        await inputGate.WaitAsync();
        try{var agent=control;control=null;if(agent!=null)await agent.End();}
        finally{inputGate.Release();stopping=false;controlItem.Header="Enable touch control";display.Cursor=Cursors.Arrow;}
    }
    private void ScaleWindow(double factor)=>ResizeTo(Height*factor);
    private void ResizeTo(double height)
    {
        var area=SystemParameters.WorkArea;
        double outerRatio=(ratio*322+18)/340;
        Height=Math.Clamp(height,280,Math.Min(area.Height,area.Width*outerRatio));
        Width=Height/outerRatio;
    }
    public void ShowFrame(BitmapSource? bitmap)
    {
        if(bitmap!=null){
            frameAt=Stopwatch.GetTimestamp();
            double next=(double)bitmap.PixelHeight/bitmap.PixelWidth;
            if(Math.Abs(next-ratio)>0.01){ratio=next;surface.Height=322*ratio+18;ResizeTo(Height);}
            image.ImageSource=bitmap;if(!ReferenceEquals(display.Fill,image))display.Fill=image;if(placeholder.Visibility!=Visibility.Collapsed)placeholder.Visibility=Visibility.Collapsed;if(!copyItem.IsEnabled)copyItem.IsEnabled=true;
        }else{
            image.ImageSource=null;display.Fill=Brushes.Black;placeholder.Visibility=Visibility.Visible;copyItem.IsEnabled=false;placeholder.Text=status;
        }
    }
    public void SetStatus(string message){status=message;statusItem.Header=message;if(placeholder.Visibility==Visibility.Visible)placeholder.Text=message;}
    public void SetStopped(){native?.Close();_ = StopControl();placeholder.Text=status+"\nClose this window to restart.";copyItem.IsEnabled=false;}
}
