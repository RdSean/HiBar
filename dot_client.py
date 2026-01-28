import os
import json
import base64
import requests
from PIL import Image, ImageDraw, ImageFont
from io import BytesIO

# ================= 配置区域 =================
# 请在此处填入你的 API 密钥和设备 ID
# API 文档: https://dot.mindreset.tech/docs/service/open/text_api
DEVICE_ID = "48F6EE57A2F0"  # 例如: ABCD1234ABCD
# 在 Dot App 中获取
API_KEY = "dot_app_hDcBixjOyzUeLxFdKJmSoGhUpsBdJnrumcCuCigejKfpYftNRWMgsMIOwRNreBEO"

# API 基础地址
BASE_URL = "https://dot.mindreset.tech/api/authV2/open/device"

# 请求头 (通常需要包含 Authorization 或相关认证信息，具体请参考 App 内说明或文档)
# 假设 API Key 是通过 Header 传递，如果是在 Body 中，请修改对应函数
HEADERS = {
    "Content-Type": "application/json",
    "Authorization": f"Bearer {API_KEY}" # 如果是 Bearer Token 格式
    # 如果是用特定 Header key，请修改这里，例如: "x-api-key": API_KEY
}

# 图像规格
IMG_WIDTH = 296
IMG_HEIGHT = 152

def generate_demo_image(text="Hello Dot."):
    """
    生成一张 296x152 的图片
    """
    # 创建白色背景图片 (mode '1' for 1-bit pixels, black and white, stored with one pixel per byte, or 'L' or 'RGB')
    # 墨水屏通常支持黑白或灰度，这里生成 RGB 方便预览，转 Base64 时会自动处理格式
    image = Image.new('RGB', (IMG_WIDTH, IMG_HEIGHT), color=(255, 255, 255))
    draw = ImageDraw.Draw(image)
    
    # 尝试加载一个默认字体，如果失败则使用默认
    try:
        # Mac OS 常见字体路径，Linux/Windows 可能不同
        font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 40)
        small_font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 20)
    except IOError:
        font = ImageFont.load_default()
        small_font = ImageFont.load_default()

    # 绘制矩形边框
    draw.rectangle([(0, 0), (IMG_WIDTH-1, IMG_HEIGHT-1)], outline=(0, 0, 0), width=2)
    
    # 绘制文字 (居中)
    # 获取文字大小 (bbox)
    text_bbox = draw.textbbox((0, 0), text, font=font)
    text_width = text_bbox[2] - text_bbox[0]
    text_height = text_bbox[3] - text_bbox[1]
    
    x = (IMG_WIDTH - text_width) / 2
    y = (IMG_HEIGHT - text_height) / 2 - 20 # 稍微向上偏移
    
    draw.text((x, y), text, fill=(0, 0, 0), font=font)
    
    # 绘制底部小字
    sub_text = "296 x 152 px"
    sub_bbox = draw.textbbox((0, 0), sub_text, font=small_font)
    sub_w = sub_bbox[2] - sub_bbox[0]
    draw.text(((IMG_WIDTH - sub_w) / 2, y + text_height + 10), sub_text, fill=(100, 100, 100), font=small_font)

    print(f"[生成] 图片已生成: {IMG_WIDTH}x{IMG_HEIGHT}")
    return image

def save_and_convert_base64(image, filename="dot_generated.png"):
    """
    保存图片到本地并转换为 Base64
    """
    # 1. 保存文件
    image.save(filename)
    print(f"[保存] 图片已保存至: {filename}")
    
    # 2. 转 Base64
    buffered = BytesIO()
    image.save(buffered, format="PNG")
    img_byte = buffered.getvalue()
    base64_str = base64.b64encode(img_byte).decode('utf-8')
    
    print(f"[转码] Base64 字符串生成完毕 (长度: {len(base64_str)})")
    return base64_str

def push_text(message, device_id=DEVICE_ID):
    """
    推送文字到设备
    文档: https://dot.mindreset.tech/docs/service/open/text_api
    """
    if device_id == "YOUR_DEVICE_ID_HERE":
        print("[错误] 请先配置 DEVICE_ID")
        return

    url = f"{BASE_URL}/{device_id}/text"
    
    payload = {
        "message": message,
        "refreshNow": True,
        "title": "Dot Python Script",
        "icon": "123" # 示例 Icon ID，需参考文档
    }
    
    try:
        print(f"[推送] 正在发送文字到设备 {device_id}...")
        response = requests.post(url, json=payload, headers=HEADERS)
        response.raise_for_status() # 检查 HTTP 错误
        
        result = response.json()
        print(f"[成功] 响应: {json.dumps(result, ensure_ascii=False, indent=2)}")
        
    except requests.exceptions.RequestException as e:
        print(f"[失败] 请求出错: {e}")
        if hasattr(e, 'response') and e.response is not None:
             print(f"响应内容: {e.response.text}")

def push_image(base64_img, device_id=DEVICE_ID):
    """
    推送图片到设备
    文档: https://dot.mindreset.tech/docs/service/open/image_api
    """
    if device_id == "YOUR_DEVICE_ID_HERE":
        print("[错误] 请先配置 DEVICE_ID")
        return

    # 打印 base64 方便复制
    print("=== Base64 图片数据（可直接复制）===")
    print(base64_img)
    print("=====================================")

    url = f"{BASE_URL}/{device_id}/image"
    
    payload = {
        "image": base64_img,
        "refreshNow": True,
        "ditherType": 0, # 0: Floyd-Steinberg (默认)
    }
    
    try:
        print(f"[推送] 正在发送图片到设备 {device_id}...")
        response = requests.post(url, json=payload, headers=HEADERS)
        response.raise_for_status()
        
        result = response.json()
        print(f"[成功] 响应: {json.dumps(result, ensure_ascii=False, indent=2)}")
        
    except requests.exceptions.RequestException as e:
        print(f"[失败] 请求出错: {e}")
        if hasattr(e, 'response') and e.response is not None:
             print(f"响应内容: {e.response.text}")

if __name__ == "__main__":
    print("=== Dot. 设备控制脚本启动 ===")
    
    # 1. 生成图片
    img = generate_demo_image("Hi, Dot!")
    
    # 2. 保存并获取 Base64
    b64_data = save_and_convert_base64(img)
    
    # 3. 推送测试 (默认注释，配置好 Key 后取消注释运行)
    if DEVICE_ID != "YOUR_DEVICE_ID_HERE":
        # 推送文字
        # push_text("Hello from Python!")
        
        # 推送图片  
        push_image(b64_data)
        pass
    else:
        print("\n[提示] 请打开脚本修改 DEVICE_ID 和 API_KEY 以启用推送功能。")
