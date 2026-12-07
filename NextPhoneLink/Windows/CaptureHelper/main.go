package main
import (
    "bufio"
    "encoding/binary"
    "fmt"
    "log/slog"
    "os"
    "strings"
    "github.com/danielpaulus/go-ios/ios"
    "github.com/danielpaulus/go-ios/ios/instruments"
)
func run() error {
    if len(os.Args)==2 && os.Args[1]=="--version" {fmt.Println("Next Phone Link capture 1");return nil}
    if len(os.Args)!=2 {return fmt.Errorf("expected selected USB device identifier")}
    list,err:=ios.ListDevices()
    if err!=nil{return err}
    for _,device:=range list.DeviceList {
        if !strings.EqualFold(device.Properties.SerialNumber,os.Args[1]) || !strings.EqualFold(device.ConnectionTypeLabel(),"USB"){continue}
        conn,err:=instruments.NewScreenshotService(device)
        if err!=nil{return err}
        defer conn.Close()
        input:=bufio.NewReader(os.Stdin)
        output:=bufio.NewWriter(os.Stdout)
        for {
            cmd,err:=input.ReadByte()
            if err!=nil||cmd==0{return nil}
            if cmd!=1{return fmt.Errorf("invalid frame request")}
            data,err:=conn.TakeScreenshot()
            if err!=nil{return err}
            if len(data)==0||len(data)>32*1024*1024{return fmt.Errorf("invalid frame size")}
            if err=binary.Write(output,binary.BigEndian,uint32(len(data)));err!=nil{return err}
            if _,err=output.Write(data);err!=nil{return err}
            if err=output.Flush();err!=nil{return err}
        }
    }
    return fmt.Errorf("selected USB device unavailable")
}
func main(){
    slog.SetDefault(slog.New(slog.NewTextHandler(os.Stderr,&slog.HandlerOptions{Level:slog.LevelWarn})))
    if err:=run();err!=nil{fmt.Fprintln(os.Stderr,err);os.Exit(1)}
}
