/* Read-only installed application inventory for Next Phone Link. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <fcntl.h>
#include <io.h>
#include <libimobiledevice/libimobiledevice.h>
#include <libimobiledevice/installation_proxy.h>
#include <plist/plist.h>
int main(int argc,char **argv){
    if(argc==2 && !strcmp(argv[1],"--version")){puts("Next Phone Link inventory helper 1");return 0;}
    if(argc!=2 || strlen(argv[1])<20 || strlen(argv[1])>64){fputs("Expected USB UDID\n",stderr);return 2;}
    for(const char *p=argv[1];*p;p++)if(!isxdigit((unsigned char)*p)&&*p!='-'){fputs("Invalid UDID\n",stderr);return 2;}
    idevice_t device=NULL;instproxy_client_t client=NULL;plist_t opts=NULL,apps=NULL;char *xml=NULL;uint32_t length=0;int result=1;
    idevice_error_t d=idevice_new_with_options(&device,argv[1],IDEVICE_LOOKUP_USBMUX);
    if(d!=IDEVICE_E_SUCCESS){fprintf(stderr,"USB connection failed (%d)\n",(int)d);goto done;}
    instproxy_error_t e=instproxy_client_start_service(device,&client,"NextPhoneLinkInventory");
    if(e!=INSTPROXY_E_SUCCESS){fprintf(stderr,"Unlock the iPhone and trust this computer; installation proxy unavailable (%d)\n",(int)e);goto done;}
    opts=instproxy_client_options_new();
    if(!opts)goto done;
    instproxy_client_options_add(opts,"ApplicationType","Any",NULL);
    instproxy_client_options_set_return_attributes(opts,"CFBundleIdentifier","CFBundleDisplayName","CFBundleName","CFBundleShortVersionString","CFBundleVersion",NULL);
    e=instproxy_browse(client,opts,&apps);
    if(e!=INSTPROXY_E_SUCCESS||!apps){fprintf(stderr,"Read-only app browse failed (%d)\n",(int)e);goto done;}
    plist_to_xml(apps,&xml,&length);
    if(!xml||!length){fputs("No inventory response\n",stderr);goto done;}
    _setmode(_fileno(stdout),_O_BINARY);
    result=fwrite(xml,1,length,stdout)==length?0:1;
done:
    if(xml)plist_mem_free(xml);
    if(apps)plist_free(apps);
    if(opts)instproxy_client_options_free(opts);
    if(client)instproxy_client_free(client);
    if(device)idevice_free(device);
    return result;
}
