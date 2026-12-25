// iconx.exe <outdir> <file>...: for each file (.exe or .lnk, Windows path) writes <outdir>\<n>.rgba
// = int32 width, int32 height, then BGRA rows top-down, straight alpha. The app turns it into PNG.
// Uses the icon Windows itself shows (.lnk resolved by the shell), 64 px when the file has it.
#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <shlguid.h>
#include <stdio.h>
#include <stdlib.h>

static int dump(HICON ic, const wchar_t *out)
{
    ICONINFO ii;
    BITMAP bm;
    if (!GetIconInfo(ic, &ii)) return 0;
    if (!ii.hbmColor) { DeleteObject(ii.hbmMask); return 0; }   /* 1-bit icon: mask only, skip */
    GetObjectW(ii.hbmColor, sizeof bm, &bm);
    int w = bm.bmWidth, h = bm.bmHeight;
    if (w <= 0 || h <= 0 || w > 512 || h > 512) { DeleteObject(ii.hbmColor); DeleteObject(ii.hbmMask); return 0; }
    BITMAPINFO bi = { .bmiHeader = { sizeof(BITMAPINFOHEADER), w, -h, 1, 32, BI_RGB } };
    unsigned char *px = calloc(w * h, 4), *mk = calloc(w * h, 4);
    if (!px || !mk) { free(px); free(mk); DeleteObject(ii.hbmColor); DeleteObject(ii.hbmMask); return 0; }
    HDC dc = GetDC(0);
    GetDIBits(dc, ii.hbmColor, 0, h, px, &bi, DIB_RGB_COLORS);
    GetDIBits(dc, ii.hbmMask, 0, h, mk, &bi, DIB_RGB_COLORS);
    ReleaseDC(0, dc);
    int alpha = 0;
    for (int i = 0; i < w * h; i++) alpha |= px[i * 4 + 3];
    if (!alpha)   /* old icons: transparency is in the AND mask (white = transparent) */
        for (int i = 0; i < w * h; i++) px[i * 4 + 3] = mk[i * 4] ? 0 : 255;
    FILE *f = _wfopen(out, L"wb");
    if (f) { fwrite(&w, 4, 1, f); fwrite(&h, 4, 1, f); fwrite(px, 4, w * h, f); fclose(f); }
    free(px); free(mk);
    DeleteObject(ii.hbmColor); DeleteObject(ii.hbmMask);
    return f != NULL;
}

int wmain(int argc, wchar_t **argv)
{
    CoInitialize(NULL);
    for (int i = 2; i < argc; i++)
    {
        wchar_t out[MAX_PATH], loc[MAX_PATH];
        HICON ic = NULL;
        SHFILEINFOW fi = {0};
        swprintf(out, MAX_PATH, L"%ls\\%d.rgba", argv[1], i - 2);
        /* .lnk: its own icon location, else its target program */
        int idx = 0;
        lstrcpynW(loc, argv[i], MAX_PATH);
        size_t n = wcslen(argv[i]);
        if (n > 4 && !_wcsicmp(argv[i] + n - 4, L".lnk"))
        {
            IShellLinkW *sl; IPersistFile *pf;
            loc[0] = 0;
            if (SUCCEEDED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&sl)))
            {
                if (SUCCEEDED(sl->lpVtbl->QueryInterface(sl, &IID_IPersistFile, (void **)&pf)))
                {
                    if (SUCCEEDED(pf->lpVtbl->Load(pf, argv[i], STGM_READ)))
                    {
                        sl->lpVtbl->GetIconLocation(sl, loc, MAX_PATH, &idx);
                        if (!loc[0]) { sl->lpVtbl->GetPath(sl, loc, MAX_PATH, NULL, 0); idx = 0; }
                    }
                    pf->lpVtbl->Release(pf);
                }
                sl->lpVtbl->Release(sl);
            }
        }
        if (loc[0]) { UINT id; PrivateExtractIconsW(loc, idx, 64, 64, &ic, &id, 1, 0); }
        if (!ic && SHGetFileInfoW(argv[i], 0, &fi, sizeof fi, SHGFI_ICON | SHGFI_LARGEICON)) ic = fi.hIcon;
        if (ic) { dump(ic, out); DestroyIcon(ic); }
    }
    return 0;
}
