# Conda + OpenCV 部署记录

## 状态
- Miniforge 安装路径：`/home/radxa/miniforge3`
- Conda 环境：`cv`
- Python：`3.11`
- OpenCV：`4.13.0`
- NumPy：`2.4.2`

## 基本使用
```bash
source ~/miniforge3/bin/activate
conda activate cv
```

## 摄像头快速验证
```bash
python ~/opencv_camera_check.py
```

验证成功时会输出：
- 打开的设备（当前为 `/dev/video22`）
- 分辨率
- 读取帧数
- 测试图片路径（默认 `/tmp/opencv_test.jpg`）

## 关键配置
- `auto_activate_base: false`
- `channel_priority: strict`
- channel 使用清华 conda-forge 镜像
