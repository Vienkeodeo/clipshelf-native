# ClipShelf

App web cục bộ để lưu text bạn copy, ảnh trong clipboard và ảnh màn hình vừa chụp.

## Chạy app

```bash
cd "/Users/buicaothanh/Documents/New project 2"
python3 -m http.server 4173
```

Mở:

```text
http://localhost:4173
```

## Cài trên macOS

App có thể được đóng gói thành `/Applications/ClipShelf.app`.
Khi mở app:

- app tự chạy web server nội bộ
- tự mở Chrome vào đúng địa chỉ local
- giữ nguyên dữ liệu trong `localStorage` của Chrome

## Native macOS

Workspace này cũng có bản native:

```bash
cd "/Users/buicaothanh/Documents/New project 2"
./macos/package_native_app.sh
open -a "/Applications/ClipShelfNative.app"
```

Ban native:

- khong can Chrome
- theo doi clipboard he thong
- luu du lieu tai `~/Library/Application Support/ClipShelfNative`
- anh duoc luu thanh file PNG rieng

## Tính năng

- Lưu text trực tiếp từ clipboard
- Lưu ảnh trực tiếp từ clipboard
- Tự lưu khi bạn dán (`Cmd+V`) text hoặc ảnh vào trang
- Chụp màn hình bằng trình chọn screen share của Chrome
- Kéo thả file ảnh vào app
- Tìm kiếm, lọc, tải xuống hoặc copy lại từng mục
- Lưu dữ liệu trong `localStorage` của trình duyệt

## Ghi chú

- Đọc clipboard ảnh cần cấp quyền cho trang trong Chrome.
- Vì dữ liệu đang lưu ở `localStorage`, nếu bạn xóa dữ liệu trang thì kho lưu trữ cũng mất theo.
