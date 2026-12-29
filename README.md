# GIAO TIẾP I2C VỚI MODULE DS3231 VÀ HIỂN THỊ LCD TRÊN ARTY A7-35T

**Học phần:** Thực tập cơ sở 2  
**Đề tài:** Giao tiếp I2C điều khiển module thời gian thực DS3231 và hiển thị LCD trên FPGA Arty A7-35T  
**Sinh viên thực hiện:** Nguyễn Sơn Hải - MSSV: DT070213 - Lớp: D702 
**Giảng viên hướng dẫn:** ThS. Nguyễn Thanh Ngọc 
**Ngôn ngữ mô tả phần cứng:** VHDL (Xilinx Vivado 2022.2)

---

## 1. Giới thiệu đề tài

Đề tài xây dựng hệ thống giao tiếp **I2C** giữa bo mạch FPGA **Digilent Arty A7-35T**, module thời gian thực **DS3231** và màn hình **LCD**.

Hệ thống được thiết kế bằng ngôn ngữ **VHDL** trên phần mềm **Xilinx Vivado 2022.2**, thực hiện truyền/nhận dữ liệu qua bus I2C để xử lý và hiển thị lên màn hình LCD.

---

## 2. Cấu trúc kho lưu trữ

| Đường dẫn | Mô tả chức năng |
| :--- | :--- |
| `ds3231_lcd_top.vhd` | Module đỉnh (Top Module), kết nối và điều phối hoạt động giữa I2C, DS3231 và LCD. |
| `i2c_master.vhd` | Module điều khiển giao tiếp I2C (tạo xung clock SCL, truyền/nhận dữ liệu SDA). |
| `tb_i2c_master.vhd` | Testbench mô phỏng kiểm tra hoạt động của module `i2c_master.vhd`. |
| `arty_a7_35.xdc` | Tệp ràng buộc chân vật lý trên bo mạch FPGA Digilent Arty A7-35T. |
| `waveform.png` | Hình ảnh dạng sóng mô phỏng trên Vivado. |
| `kit.jpg` | Hình ảnh bo mạch / phần cứng thực tế. |
| `lcd hien nen xanh.jpg` | Hình ảnh thử nghiệm LCD sáng nền xanh. |
| `lcd hien o vuong.jpg` | Hình ảnh thử nghiệm LCD hiển thị ô vuông. |
| `ket qua.jpg` | Hình ảnh kết quả chạy thực tế của hệ thống. |
| `video1.mp4` | Video demo hoạt động thực tế (phần 1). |
| `video2.mp4` | Video demo hoạt động thực tế (phần 2). |

---

## 3. Sơ đồ kết nối phần cứng (`arty_a7_35.xdc`)

*(Bạn đối chiếu lại với file `arty_a7_35.xdc` và điền đúng chân thực tế nếu khác)*

| Tín hiệu | Chân FPGA (Arty A7-35T) | Chuẩn I/O | Mô tả |
| :--- | :--- | :--- | :--- |
| `clk` | E3 | LVCMOS33 | Xung nhịp hệ thống 100 MHz |
| `rst` | D9 | LVCMOS33 | Nút nhấn reset |
| `scl` | [Điền chân] | LVCMOS33 | Xung clock I2C |
| `sda` | [Điền chân] | LVCMOS33 | Đường dữ liệu I2C |

---

## 4. Kết quả mô phỏng và thử nghiệm

**1. Dạng sóng mô phỏng:**

![Simulation Waveform](waveform.png)

**2. Hình ảnh phần cứng:**

![Kit FPGA](kit.jpg)

**3. Quá trình kiểm thử LCD:**

![LCD Nen Xanh](lcd%20hien%20nen%20xanh.jpg)

![LCD O Vuong](lcd%20hien%20o%20vuong.jpg)

**4. Kết quả thực tế:**

![Ket Qua](ket%20qua.jpg)

**5. Video Demo:**
- [Xem video 1 (`video1.mp4`)](video1.mp4)
- [Xem video 2 (`video2.mp4`)](video2.mp4)

---

## 5. Hướng dẫn chạy thiết kế

### 5.1. Phần mềm và phần cứng cần thiết
- Xilinx Vivado 2022.2
- Bo mạch FPGA Digilent Arty A7-35T
- Module DS3231, màn hình LCD, mạch chuyển đổi mức logic(3.3V-5V) và dây kết nối

### 5.2. Các bước thực hiện
1. Mở Vivado 2022.2 và tạo project mới chọn bo mạch **Arty A7-35T**.
2. Thêm `ds3231_lcd_top.vhd` và `i2c_master.vhd` vào **Design Sources**.
3. Thêm `tb_i2c_master.vhd` vào **Simulation Sources** (nếu muốn chạy mô phỏng).
4. Đặt `ds3231_lcd_top.vhd` làm **Top Module** và thêm `arty_a7_35.xdc` vào **Constraints**.
5. Chạy **Run Synthesis** → **Run Implementation** → **Generate Bitstream**.
6. Kết nối bo mạch Arty A7-35T qua USB, mở **Hardware Manager** và nạp file `.bit` xuống FPGA.
