using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace NextPhoneLink;

// Standalone control panel, intentionally independent from the video renderer.
internal sealed class NativeHidWindow : Window
{
    private readonly NativeHid hid=new();
    private readonly TextBlock status=new(){Text="Not started",TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,8,0,8)};
    private readonly ComboBox peers=new(){Margin=new Thickness(0,6,0,6)};
    private readonly TextBox text=new(){MaxLength=64,Margin=new Thickness(0,6,0,6)};
    private readonly Border pad=new(){Height=126,Background=new SolidColorBrush(Color.FromRgb(39,49,63)),CornerRadius=new CornerRadius(10),Margin=new Thickness(0,6,0,6)};
    private readonly DispatcherTimer tick=new(){Interval=TimeSpan.FromMilliseconds(30)};
    private Point? last;
    private int dx,dy,wheel,buttons,sentButtons;
    private bool sending,closing,started;
    private bool clickBusy;
    private readonly Button arm=new(){Content="Authorize selected iPhone (5 min)",Margin=new Thickness(0,4,0,4)};
    public bool Armed=>hid.Armed&&!closing;
    public NativeHidWindow(){
        Title="Next Phone Link · Native Bluetooth control";Width=390;SizeToContent=SizeToContent.Height;ResizeMode=ResizeMode.NoResize;
        var stack=new StackPanel{Margin=new Thickness(16)};
        void Label(string s)=>stack.Children.Add(new TextBlock{Text=s,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,4,0,4)});
        Button Add(string s,Func<Task> action){var b=new Button{Content=s,Margin=new Thickness(0,4,0,4),Padding=new Thickness(8)};b.Click+=async(_,_)=>{b.IsEnabled=false;try{await action();}catch(Exception ex){status.Text=ex.Message;}finally{if(!closing)b.IsEnabled=true;}};stack.Children.Add(b);return b;}
        Label("Unlock your iPhone. Start the accessory, then open Settings > Accessibility > Touch > AssistiveTouch > Devices > Bluetooth Devices. Enable AssistiveTouch and approve pairing on both devices.");
        Add("Start native Bluetooth accessory",async()=>{await hid.Start();started=true;status.Text=hid.Status+" · pair on iPhone, then refresh.";});
        Add("Refresh paired HID devices",async()=>{peers.ItemsSource=await hid.Peers();status.Text=peers.Items.Count==0?hid.Status+" · no bonded HID subscriber yet.":"Select your own iPhone below.";});
        stack.Children.Add(peers);
        stack.Children.Add(arm);
        arm.Click+=async(_,_)=>{
            if(peers.SelectedItem is not NativeHid.Peer p){status.Text="Select the paired iPhone first.";return;}
            if(MessageBox.Show(this,"Enable input only to your unlocked "+p.Name+"? Keep the iPhone visible and stop when finished.","Confirm device",MessageBoxButton.YesNo)!=MessageBoxResult.Yes)return;
            arm.IsEnabled=false;try{await hid.Arm(p);status.Text="Armed for "+p.Name+" · move pointer and verify physically.";tick.Start();}catch(Exception ex){status.Text=ex.Message;}finally{arm.IsEnabled=true;}
        };
        Label("Trackpad: drag here to move the visible iPhone pointer. Use Click, Hold/Release or scroll. In the live mirror, hover moves the pointer and left click/drag uses the selected device.");
        pad.Child=new TextBlock{Text="Relative pointer pad",Foreground=Brushes.White,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center};
        stack.Children.Add(pad);
        pad.MouseLeftButtonDown+=(_,e)=>{if(!Armed)return;last=e.GetPosition(pad);pad.CaptureMouse();};
        pad.MouseMove+=(_,e)=>{if(last is not Point p||e.LeftButton!=MouseButtonState.Pressed)return;var n=e.GetPosition(pad);Move(n.X-p.X,n.Y-p.Y);last=n;};
        pad.MouseLeftButtonUp+=(_,_)=>{last=null;pad.ReleaseMouseCapture();};pad.LostMouseCapture+=(_,_)=>last=null;
        pad.MouseWheel+=(_,e)=>{Scroll(e.Delta);e.Handled=true;};
        Add("Click current iPhone pointer",async()=>{if(!Armed||clickBusy)return;clickBusy=true;try{await hid.Mouse(1,0,0,0);await Task.Delay(55);await hid.Mouse(0,0,0,0);status.Text="Click sent · verify on iPhone";}finally{clickBusy=false;}});
        Add("Hold / release left button",()=>{if(Armed){SetButton(buttons==0);status.Text=buttons==0?"Button released":"Button held · move pointer";}return Task.CompletedTask;});
        Label("Keyboard test: first focus a normal text field on the unlocked iPhone (not a passcode or password field).");
        stack.Children.Add(text);
        Add("Send typed test text",async()=>{await hid.Type(text.Text);status.Text="Keyboard reports sent · verify on iPhone.";});
        Add("Stop input and release buttons",async()=>{tick.Stop();Clear();await hid.Disarm();status.Text="Disarmed. Pairing remains in Windows/iOS.";});
        stack.Children.Add(status);Content=stack;
        tick.Tick+=async(_,_)=>{
            if(!Armed){tick.Stop();Clear();await hid.Disarm();status.Text="Session expired or suspended; authorize again.";return;}
            if(sending||clickBusy||(dx==0&&dy==0&&wheel==0&&buttons==sentButtons))return;
            sending=true;int x=Math.Clamp(dx,-127,127),y=Math.Clamp(dy,-127,127),w=Math.Clamp(wheel,-127,127),b=buttons;dx-=x;dy-=y;wheel-=w;
            try{await hid.Mouse(b,x,y,w);sentButtons=b;}catch(Exception ex){tick.Stop();Clear();await hid.Disarm();status.Text=ex.Message;}
            finally{sending=false;}
        };
        Deactivated+=(_,_)=>{if(buttons!=0)SetButton(false);last=null;};
        Closing+=async(_,e)=>{
            if(closing)return;e.Cancel=true;closing=true;tick.Stop();Clear();try{await hid.Disarm();}finally{hid.Dispose();Close();}
        };
    }
    private void Clear(){dx=dy=wheel=buttons=sentButtons=0;last=null;}
    public void Move(double x,double y){if(!Armed)return;dx=Math.Clamp(dx+(int)Math.Round(x*1.5),-240,240);dy=Math.Clamp(dy+(int)Math.Round(y*1.5),-240,240);}
    public void Scroll(int delta){if(Armed)wheel=Math.Clamp(wheel+Math.Sign(delta)*3,-15,15);}
    public void SetButton(bool down){if(Armed)buttons=down?1:0;}
    public async Task MirrorClick(){
        if(!Armed||clickBusy)return;clickBusy=true;
        try{await hid.Mouse(1,0,0,0);await Task.Delay(55);await hid.Mouse(0,0,0,0);}
        catch(Exception ex){status.Text=ex.Message;await hid.Disarm();Clear();}
        finally{clickBusy=false;}
    }
    public void PauseMirror(){SetButton(false);}
}
