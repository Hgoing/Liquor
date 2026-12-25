#define COBJMACROS
#include <windows.h>
#include <d3d11.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <stdio.h>
int main(void){
  ID3D11Device *dev; UINT tok; IMFDXGIDeviceManager *mgr; IMFAttributes *a; IMFSourceReader *r; IMFMediaType *t;
  HRESULT hr; int frames=0;
  CoInitializeEx(NULL,COINIT_MULTITHREADED); MFStartup(MF_VERSION,0);
  hr=D3D11CreateDevice(NULL,D3D_DRIVER_TYPE_HARDWARE,NULL,D3D11_CREATE_DEVICE_VIDEO_SUPPORT,NULL,0,D3D11_SDK_VERSION,&dev,NULL,NULL); printf("device %08lx\n",hr); if(FAILED(hr))return 1;
  MFCreateDXGIDeviceManager(&tok,&mgr); IMFDXGIDeviceManager_ResetDevice(mgr,(IUnknown*)dev,tok);
  MFCreateAttributes(&a,2); IMFAttributes_SetUnknown(a,&MF_SOURCE_READER_D3D_MANAGER,(IUnknown*)mgr);
  IMFAttributes_SetUINT32(a,&MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING,TRUE);
  hr=MFCreateSourceReaderFromURL(L"C:\\t.mp4",a,&r); printf("reader %08lx\n",hr); if(FAILED(hr))return 1;
  MFCreateMediaType(&t); IMFMediaType_SetGUID(t,&MF_MT_MAJOR_TYPE,&MFMediaType_Video); IMFMediaType_SetGUID(t,&MF_MT_SUBTYPE,&MFVideoFormat_NV12);
  hr=IMFSourceReader_SetCurrentMediaType(r,MF_SOURCE_READER_FIRST_VIDEO_STREAM,NULL,t); printf("settype NV12 %08lx\n",hr);
  for(int i=0;i<40;i++){DWORD f=0; LONGLONG ts; IMFSample *s=NULL;
    hr=IMFSourceReader_ReadSample(r,MF_SOURCE_READER_FIRST_VIDEO_STREAM,0,NULL,&f,&ts,&s);
    if(FAILED(hr)){printf("read fail %08lx\n",hr);break;} if(s){frames++;IMFSample_Release(s);} if(f&MF_SOURCE_READERF_ENDOFSTREAM)break;}
  printf("FRAMES %d\n",frames); return frames>0?0:1;}
