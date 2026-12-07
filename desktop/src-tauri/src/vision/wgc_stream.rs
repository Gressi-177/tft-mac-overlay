use super::roi_cropper::downscale_bgra_even;
use super::{BgraFrame, FrameCapturer};
use std::time::{Duration, Instant};
use windows::core::Interface;
use windows::Graphics::Capture::{Direct3D11CaptureFramePool, GraphicsCaptureItem};
use windows::Graphics::DirectX::Direct3D11::IDirect3DDevice;
use windows::Graphics::DirectX::DirectXPixelFormat;
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::Graphics::Direct3D::{D3D_DRIVER_TYPE_HARDWARE, D3D_FEATURE_LEVEL_11_0};
use windows::Win32::Graphics::Direct3D11::{
    D3D11CreateDevice, ID3D11Device, ID3D11DeviceContext, ID3D11Texture2D,
    D3D11_CPU_ACCESS_READ, D3D11_CREATE_DEVICE_BGRA_SUPPORT, D3D11_MAPPED_SUBRESOURCE,
    D3D11_MAP_READ, D3D11_SDK_VERSION, D3D11_TEXTURE2D_DESC, D3D11_USAGE_STAGING,
};
use windows::Win32::Graphics::Dxgi::IDXGIDevice;
use windows::Win32::Graphics::Gdi::{
    CreateCompatibleDC, CreateDIBSection, DeleteDC, DeleteObject, GdiFlush, SelectObject,
    BITMAPINFO, BITMAPINFOHEADER, BI_RGB, DIB_RGB_COLORS,
};
use windows::Win32::Storage::Xps::{PrintWindow, PRINT_WINDOW_FLAGS};
use windows::Win32::System::WinRT::Direct3D11::{
    CreateDirect3D11DeviceFromDXGIDevice, IDirect3DDxgiInterfaceAccess,
};
use windows::Win32::System::WinRT::Graphics::Capture::IGraphicsCaptureItemInterop;
use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};
use windows::Win32::UI::WindowsAndMessaging::GetClientRect;

struct Defer<F: FnOnce()>(Option<F>);
impl<F: FnOnce()> Defer<F> {
    fn new(f: F) -> Self { Self(Some(f)) }
}
impl<F: FnOnce()> Drop for Defer<F> {
    fn drop(&mut self) { if let Some(f) = self.0.take() { f(); } }
}

thread_local! {
    static WINRT_INITED: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

fn ensure_winrt_thread() {
    WINRT_INITED.with(|flag| {
        if !flag.get() {
            let _ = unsafe { RoInitialize(RO_INIT_MULTITHREADED) };
            flag.set(true);
        }
    });
}

pub struct WindowsFrameCapturer;

impl FrameCapturer for WindowsFrameCapturer {
    fn capture_hwnd(&self, hwnd_raw: isize, max_width: u32) -> Result<BgraFrame, String> {
        if hwnd_raw == 0 { return Err("Invalid HWND (0)".into()); }
        let hwnd = HWND(hwnd_raw as *mut _);
        if let Ok(frame) = capture_via_wgc(hwnd) {
            return Ok(downscale_bgra_even(&frame, max_width));
        }
        let fallback = capture_via_print_window(hwnd)?;
        Ok(downscale_bgra_even(&fallback, max_width))
    }
}

fn capture_via_wgc(hwnd: HWND) -> Result<BgraFrame, String> {
    ensure_winrt_thread();
    unsafe {
        let interop = windows::core::factory::<GraphicsCaptureItem, IGraphicsCaptureItemInterop>()
            .map_err(|e| format!("WGC interop: {e}"))?;
        let item: GraphicsCaptureItem = interop.CreateForWindow(hwnd).map_err(|e| format!("CreateForWindow: {e}"))?;
        let size = item.Size().map_err(|e| e.to_string())?;
        if size.Width <= 0 || size.Height <= 0 || size.Width > 8192 || size.Height > 8192 {
            return Err("Invalid WGC window size".into());
        }

        let (d3d_device, d3d_ctx) = create_d3d11_device()?;
        let dxgi: IDXGIDevice = d3d_device.cast().map_err(|e| e.to_string())?;
        let inspectable = CreateDirect3D11DeviceFromDXGIDevice(&dxgi).map_err(|e| e.to_string())?;
        let winrt_dev: IDirect3DDevice = inspectable.cast().map_err(|e| e.to_string())?;

        let pool = Direct3D11CaptureFramePool::CreateFreeThreaded(
            &winrt_dev, DirectXPixelFormat::B8G8R8A8UIntNormalized, 1, size,
        ).map_err(|e| format!("FramePool: {e}"))?;
        let pool_c = pool.clone();
        let _pool_guard = Defer::new(move || { let _ = pool_c.Close(); });

        let session = pool.CreateCaptureSession(&item).map_err(|e| e.to_string())?;
        let sess_c = session.clone();
        let _sess_guard = Defer::new(move || { let _ = sess_c.Close(); });

        let _ = session.SetIsCursorCaptureEnabled(false);
        let _ = session.SetIsBorderRequired(false);
        session.StartCapture().map_err(|e| format!("StartCapture: {e}"))?;

        let deadline = Instant::now() + Duration::from_millis(350);
        let frame = loop {
            if let Ok(f) = pool.TryGetNextFrame() { break f; }
            if Instant::now() >= deadline { return Err("WGC frame timeout".into()); }
            std::thread::sleep(Duration::from_millis(10));
        };
        let frame_c = frame.clone();
        let _frame_guard = Defer::new(move || { let _ = frame_c.Close(); });

        let surface = frame.Surface().map_err(|e| e.to_string())?;
        let access: IDirect3DDxgiInterfaceAccess = surface.cast().map_err(|e| e.to_string())?;
        let tex: ID3D11Texture2D = access.GetInterface().map_err(|e| e.to_string())?;
        read_d3d11_texture_bgra(&d3d_device, &d3d_ctx, &tex)
    }
}

unsafe fn create_d3d11_device() -> Result<(ID3D11Device, ID3D11DeviceContext), String> {
    let (mut device, mut context): (Option<ID3D11Device>, Option<ID3D11DeviceContext>) = (None, None);
    D3D11CreateDevice(
        None, D3D_DRIVER_TYPE_HARDWARE, None, D3D11_CREATE_DEVICE_BGRA_SUPPORT,
        Some(&[D3D_FEATURE_LEVEL_11_0]), D3D11_SDK_VERSION,
        Some(&mut device), None, Some(&mut context),
    ).map_err(|e| format!("D3D11CreateDevice: {e}"))?;
    Ok((device.ok_or("No D3D11 device")?, context.ok_or("No D3D11 ctx")?))
}

unsafe fn read_d3d11_texture_bgra(device: &ID3D11Device, ctx: &ID3D11DeviceContext, src: &ID3D11Texture2D) -> Result<BgraFrame, String> {
    let mut desc = D3D11_TEXTURE2D_DESC::default();
    src.GetDesc(&mut desc);
    let (w, h) = (desc.Width, desc.Height);
    if w == 0 || h == 0 || w > 8192 || h > 8192 { return Err("Invalid D3D11 texture bounds".into()); }
    let dst_stride = (w as usize).checked_mul(4).ok_or("Stride overflow")?;
    let total_bytes = dst_stride.checked_mul(h as usize).ok_or("Buffer overflow")?;

    desc.Usage = D3D11_USAGE_STAGING;
    desc.BindFlags = 0;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ.0 as u32;
    desc.MiscFlags = 0;
    let mut staging: Option<ID3D11Texture2D> = None;
    device.CreateTexture2D(&desc, None, Some(&mut staging)).map_err(|e| e.to_string())?;
    let staging = staging.ok_or("Staging texture null")?;
    ctx.CopyResource(&staging, src);

    let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
    ctx.Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped)).map_err(|e| e.to_string())?;
    let _unmap_guard = Defer::new(|| ctx.Unmap(&staging, 0));

    if mapped.pData.is_null() || (mapped.RowPitch as usize) < dst_stride {
        return Err("Invalid D3D11 mapped subresource".into());
    }
    let mut data = vec![0u8; total_bytes];
    let src_ptr = mapped.pData as *const u8;
    for row in 0..h as usize {
        let src_row = std::slice::from_raw_parts(src_ptr.add(row * mapped.RowPitch as usize), dst_stride);
        data[row * dst_stride..(row + 1) * dst_stride].copy_from_slice(src_row);
    }
    Ok(BgraFrame { width: w, height: h, stride: dst_stride, data })
}

fn capture_via_print_window(hwnd: HWND) -> Result<BgraFrame, String> {
    unsafe {
        let mut rect = RECT::default();
        GetClientRect(hwnd, &mut rect).map_err(|e| format!("GetClientRect: {e}"))?;
        let w = (rect.right - rect.left).max(0) as u32;
        let h = (rect.bottom - rect.top).max(0) as u32;
        if w < 64 || h < 64 || w > 8192 || h > 8192 { return Err("Invalid client rect".into()); }
        let stride = (w as usize).checked_mul(4).ok_or("Stride overflow")?;
        let total = stride.checked_mul(h as usize).ok_or("Buffer overflow")?;
        let hdc = CreateCompatibleDC(None);
        if hdc.is_invalid() { return Err("CreateCompatibleDC failed".into()); }
        let bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: w as i32, biHeight: -(h as i32), biPlanes: 1, biBitCount: 32, biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits: *mut std::ffi::c_void = std::ptr::null_mut();
        let hbmp = CreateDIBSection(hdc, &bmi, DIB_RGB_COLORS, &mut bits, None, 0)
            .map_err(|e| { let _ = DeleteDC(hdc); format!("CreateDIBSection: {e}") })?;
        let old = SelectObject(hdc, hbmp);
        let ok = PrintWindow(hwnd, hdc, PRINT_WINDOW_FLAGS(2)).as_bool();
        let _ = GdiFlush();
        let res = if ok && !bits.is_null() {
            let mut data = vec![0u8; total];
            data.copy_from_slice(std::slice::from_raw_parts(bits as *const u8, total));
            Ok(BgraFrame { width: w, height: h, stride, data })
        } else {
            Err("PrintWindow failed or null DIB".into())
        };
        SelectObject(hdc, old);
        let _ = DeleteObject(hbmp);
        let _ = DeleteDC(hdc);
        res
    }
}
