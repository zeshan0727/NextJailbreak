using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Input;
using System.Windows.Threading;
using System.Runtime.InteropServices;
namespace NextPhoneLink;
internal sealed class NoticeBanner:Window {
    public string AppId{get;}
    private readonly Image appIcon=new(){Width=42,Height=42,Stretch=Stretch.Uniform};
    private readonly TextBlock initial=new(){FontSize=20,FontWeight=FontWeights.SemiBold,Foreground=Brushes.SteelBlue,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center};
    private readonly DispatcherTimer timer=new(){Interval=TimeSpan.FromSeconds(5)};
    public NoticeBanner(string appId,string name,ImageSource? icon,Action open){
        AppId=appId;
        Width=346;Height=102;WindowStyle=WindowStyle.None;ResizeMode=ResizeMode.NoResize;AllowsTransparency=true;Background=Brushes.Transparent;Topmost=true;ShowActivated=false;ShowInTaskbar=false;
        var work=SystemParameters.WorkArea;Left=work.Right-Width-12;Top=work.Bottom-Height-12;
        var root=new Border{CornerRadius=new CornerRadius(12),Background=new SolidColorBrush(Color.FromRgb(250,251,254)),BorderThickness=new Thickness(1),BorderBrush=new SolidColorBrush(Color.FromRgb(204,215,231)),Padding=new Thickness(12)};
        var layout=new Grid();layout.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(52)});layout.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(1,GridUnitType.Star)});layout.ColumnDefinitions.Add(new ColumnDefinition{Width=new GridLength(24)});
        var imageBox=new Grid{Width=42,Height=42,VerticalAlignment=VerticalAlignment.Center};
        var tile=new Border{Background=new SolidColorBrush(Color.FromRgb(231,238,250)),CornerRadius=new CornerRadius(9)};
        initial.Text=string.IsNullOrEmpty(name)?"?":name[..1].ToUpperInvariant();
        imageBox.Children.Add(tile);imageBox.Children.Add(initial);appIcon.Clip=new RectangleGeometry(new Rect(0,0,42,42),9,9);imageBox.Children.Add(appIcon);layout.Children.Add(imageBox);
        var labels=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(4,0,4,0)};
        labels.Children.Add(new TextBlock{Text=name,FontWeight=FontWeights.SemiBold,FontSize=15,TextTrimming=TextTrimming.CharacterEllipsis,Foreground=Brushes.Black});
        labels.Children.Add(new TextBlock{Text="New iPhone notification",Foreground=Brushes.DimGray,FontSize=12,Margin=new Thickness(0,4,0,0)});
        labels.Children.Add(new TextBlock{Text="Open Next Phone Link to view",Foreground=Brushes.DimGray,FontSize=11});
        Grid.SetColumn(labels,1);layout.Children.Add(labels);
        var close=new Button{Content="×",FontSize=16,Padding=new Thickness(0),Margin=new Thickness(0),Width=22,Height=24,VerticalAlignment=VerticalAlignment.Top,Background=Brushes.Transparent,BorderThickness=new Thickness(0),Foreground=Brushes.DimGray};
        close.Click+=(_,_)=>Close();Grid.SetColumn(close,2);layout.Children.Add(close);
        labels.Cursor=Cursors.Hand;labels.MouseLeftButtonUp+=(_,_)=>{Close();open();};imageBox.Cursor=Cursors.Hand;imageBox.MouseLeftButtonUp+=(_,_)=>{Close();open();};
        root.Child=layout;Content=root;UpdateIcon(icon);timer.Tick+=(_,_)=>Close();Loaded+=(_,_)=>timer.Start();Closed+=(_,_)=>timer.Stop();
    }
    public void UpdateIcon(ImageSource? icon){appIcon.Source=icon;initial.Visibility=icon==null?Visibility.Visible:Visibility.Collapsed;}
    [DllImport("user32.dll")] private static extern bool DestroyIcon(IntPtr handle);
    public static System.Drawing.Icon CreateBrandIcon(){
        using var bitmap=new System.Drawing.Bitmap(32,32);
        using(var g=System.Drawing.Graphics.FromImage(bitmap)){
            g.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            g.Clear(System.Drawing.Color.Transparent);
            using var blue=new System.Drawing.SolidBrush(System.Drawing.Color.FromArgb(48,93,202));g.FillEllipse(blue,1,1,30,30);
            using var pen=new System.Drawing.Pen(System.Drawing.Color.White,2.5f){StartCap=System.Drawing.Drawing2D.LineCap.Round,EndCap=System.Drawing.Drawing2D.LineCap.Round};
            g.DrawLines(pen,new[]{new System.Drawing.PointF(7,12),new System.Drawing.PointF(24,12),new System.Drawing.PointF(19,7)});
            g.DrawLines(pen,new[]{new System.Drawing.PointF(25,20),new System.Drawing.PointF(8,20),new System.Drawing.PointF(13,25)});
        }
        var handle=bitmap.GetHicon();try{using var icon=System.Drawing.Icon.FromHandle(handle);return (System.Drawing.Icon)icon.Clone();}finally{DestroyIcon(handle);}
    }
}
