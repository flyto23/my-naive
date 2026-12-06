#!/usr/bin/env bash
# 等待1秒, 避免curl下载脚本的打印与脚本本身的显示冲突, 吃掉了提示用户按回车继续的信息
sleep 1

echo -e "                     _ ___                   \n ___ ___ __ __ ___ _| |  _|___ __ __   _ ___ \n|-_ |_  |  |  |-_ | _ |   |- _|  |  |_| |_  |\n|___|___|  _  |___|___|_|_|___|  _  |___|___|\n        |_____|               |_____|        "

red='\e[91m'
green='\e[92m'
yellow='\e[93m'
magenta='\e[95m'
cyan='\e[96m'
none='\e[0m'
_red() { echo -e "${red}$*${none}"; }
_green() { echo -e "${green}$*${none}"; }
_yellow() { echo -e "${yellow}$*${none}"; }
_magenta() { echo -e "${magenta}$*${none}"; }
_cyan() { echo -e "${cyan}$*${none}"; }

error() {
    echo -e "\n${red}输入错误!${none}\n"
}

pause() {
    read -rsp "$(echo -e "按 ${green}Enter 回车键${none} 继续....或按 ${red}Ctrl + C${none} 取消.")" -d $'\n'
    echo
}

# 说明
echo
echo -e "${yellow}此脚本仅兼容于Debian 10+系统. 如果你的系统不符合,请Ctrl+C退出脚本${none}"
echo -e "可以参考 ${cyan}https://github.com/crazypeace/naive${none} 了解脚本整体思路与关键步骤."
echo -e "有问题加群 ${cyan}https://t.me/+q5WPfGjtwukyZjhl${none}"
echo "安装用法: bash my-naive.sh <domain> [netstack] [port] [username] [password] [v4_domain] [v6_domain]"
echo "卸载用法: bash my-naive.sh uninstall"
echo "----------------------------------------------------------------"

# 一键卸载函数
uninstall_naive() {
    echo
    echo -e "${red}准备卸载 NaïveProxy 及相关组件${none}"
    echo "----------------------------------------------------------------"
    echo "将清理以下内容："
    echo "  - 服务与程序: caddy 服务、/usr/bin/caddy、/etc/caddy"
    echo "  - 软件与源  : caddy 软件包、/etc/apt/sources.list.d/caddy-stable.list 及相关 keyring"
    echo "  - 网页与配置: /var/www/xkcdpw-html、/etc/naive-client、/root/_naive_url_"
    echo "  - 临时文件  : /tmp/caddy-forwardproxy-naive*、/tmp/go_naive_caddy、/tmp/caddy_naive_config.txt"
    echo

    read -rp "$(echo -e "确认执行一键卸载？请输入 ${red}y${none} 确认 [y/N]: ")" confirm_uninstall
    if [[ ! "$confirm_uninstall" =~ ^[yY]$ ]]; then
        _yellow "已取消卸载。"
        exit 0
    fi

    echo
    echo -e "${yellow}1. 停止并禁用 Caddy 服务...${none}"
    systemctl stop caddy 2>/dev/null || service caddy stop 2>/dev/null || true
    systemctl disable caddy 2>/dev/null || true

    echo -e "${yellow}2. 卸载 Caddy 软件包并清理 APT 源...${none}"
    export DEBIAN_FRONTEND=noninteractive
    apt-get remove --purge -y caddy 2>/dev/null || true
    apt-get autoremove -y 2>/dev/null || true
    rm -f /etc/apt/sources.list.d/caddy-stable.list
    rm -f /etc/apt/keyrings/caddy-stable-archive-keyring.gpg
    rm -f /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    apt-get update -qq 2>/dev/null || true

    echo -e "${yellow}3. 删除 Caddy 文件、伪装页面与客户端配置...${none}"
    rm -f /usr/bin/caddy
    rm -rf /etc/caddy
    rm -rf /var/www/xkcdpw-html
    rm -rf /etc/naive-client
    rm -f /root/_naive_url_

    echo -e "${yellow}4. 清理临时目录残留...${none}"
    rm -rf /tmp/caddy-forwardproxy-naive.tar.xz /tmp/caddy-forwardproxy-naive /tmp/go_naive_caddy /tmp/caddy_naive_config.txt

    echo
    _green "NaïveProxy 及相关脚本生成内容已全部卸载完成！"
    exit 0
}

# 检测卸载参数
case "${1:-}" in
    uninstall|remove|--uninstall|-u)
        uninstall_naive
        ;;
esac

# 确保有基础工具
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl wget sudo git jq qrencode xz-utils ca-certificates

# 本机 IP 探测 (同时获取公网 IPv4 和 IPv6)
InFaces=($(ls /sys/class/net/ | grep -E '^(eth|ens|eno|esp|enp|venet|vif|wg)' || true))
IPv4=""
IPv6=""

for i in "${InFaces[@]}"; do
    Public_IPv4=$(curl -4s --interface "$i" -m 3 https://www.cloudflare.com/cdn-cgi/trace | grep -oP "ip=\K.*$" || true)
    Public_IPv6=$(curl -6s --interface "$i" -m 3 https://www.cloudflare.com/cdn-cgi/trace | grep -oP "ip=\K.*$" || true)

    [[ -n "$Public_IPv4" ]] && IPv4="$Public_IPv4"
    [[ -n "$Public_IPv6" ]] && IPv6="$Public_IPv6"
done

[[ -z "$IPv4" ]] && IPv4=$(curl -4s -m 3 https://www.cloudflare.com/cdn-cgi/trace | grep -oP "ip=\K.*$" || true)
[[ -z "$IPv6" ]] && IPv6=$(curl -6s -m 3 https://www.cloudflare.com/cdn-cgi/trace | grep -oP "ip=\K.*$" || true)

# 通过 IP, host, 时区生成默认密码
uuidSeed="${IPv4}${IPv6}$(cat /proc/sys/kernel/hostname)$(timedatectl 2>/dev/null | awk '/Time zone/ {print $3}')"
default_uuid=$(curl -sL -m 5 "https://www.uuidtools.com/api/generate/v3/namespace/ns:dns/name/${uuidSeed}" | grep -oP '[^-]{8}-[^-]{4}-[^-]{4}-[^-]{4}-[^-]{12}' || true)
if [[ -n "$default_uuid" ]]; then
    default_pwd=$(echo "$default_uuid" | cut -d'-' -f5)
else
    default_pwd=$(echo -n "$uuidSeed" | sha256sum | cut -c1-16)
fi

# 带参数执行支持
if [ $# -ge 1 ]; then
    not_rebuild="Y"
    naive_domain=${1}

    case ${2} in
        4) netstack=4 ;;
        6) netstack=6 ;;
        *) netstack="dual" ;;
    esac

    naive_port=${3:-443}
    naive_user=${4:-$default_pwd}
    naive_pass=${5:-$naive_user}
    v4_domain=${6:-$naive_domain}
    v6_domain=${7:-$naive_domain}

    echo -e "主域名: ${cyan}${naive_domain}${none}"
    echo -e "V4 域名: ${cyan}${v4_domain}${none}"
    echo -e "V6 域名: ${cyan}${v6_domain}${none}"
    echo -e "端口: ${cyan}${naive_port}${none}"
    echo -e "用户名: ${cyan}${naive_user}${none}"
    echo -e "密码: ${cyan}${naive_pass}${none}"
fi

pause

# 安装 Caddy 官方仓库与基础包
echo
echo -e "${yellow}安装 Caddy 最新版${none}"
echo "----------------------------------------------------------------"
install -d -m 0755 /etc/apt/keyrings
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /etc/apt/keyrings/caddy-stable-archive-keyring.gpg --yes
echo "deb [signed-by=/etc/apt/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/debian/deb any-version main" | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
apt-get update -qq
apt-get install -y -qq caddy
systemctl enable caddy

# 判断系统架构
case "$(uname -m)" in
    *aarch64* | *armv8*)
        SYSTEM_ARCH="arm64"
        not_rebuild="N"
        ;;
    'amd64' | 'x86_64')
        SYSTEM_ARCH="amd64"
        ;;
    *)
        SYSTEM_ARCH="$(uname -m)"
        _red "未知架构: ${SYSTEM_ARCH}，将尝试源码编译"
        not_rebuild="N"
        ;;
esac

# 是否使用预编译 Caddy
if [[ -z $not_rebuild ]]; then
    echo
    echo -e "${yellow}本系统架构是 ${magenta}${SYSTEM_ARCH}${none}${yellow}，是否直接使用 NaïveProxy 作者编译好的 Caddy？${none}"
    echo -e "${magenta}Y${none}: 直接下载使用；${magenta}n${none}: 源码重新编译（默认 ${magenta}Y${none}）"
    while :; do
        read -rp "(Y/n): " not_rebuild
        [[ -z $not_rebuild ]] && not_rebuild="Y"
        case "$not_rebuild" in
            [yYnN]) break ;;
            *) error ;;
        esac
    done
fi

if [[ "$not_rebuild" == [yY] ]]; then
    echo
    echo -e "${yellow}下载 NaïveProxy 作者编译的 Caddy${none}"
    echo "----------------------------------------------------------------"
    cd /tmp
    rm -rf caddy-forwardproxy-naive.tar.xz caddy-forwardproxy-naive
    wget -q https://github.com/klzgrad/forwardproxy/releases/download/v2.10.0-naive/caddy-forwardproxy-naive.tar.xz
    tar -xf caddy-forwardproxy-naive.tar.xz
    cd caddy-forwardproxy-naive
    ./caddy version
elif [[ "$not_rebuild" == [nN] ]]; then
    echo
    echo -e "${yellow}编译 NaïveProxy 的 Caddy${none}"
    echo "----------------------------------------------------------------"
    cd /tmp
    bash <(curl -Ls https://github.com/crazypeace/naive/raw/main/buildcaddy.sh)
fi

# 替换 Caddy 可执行文件
echo
echo -e "${yellow}替换 Caddy 可执行文件${none}"
echo "----------------------------------------------------------------"
systemctl stop caddy || service caddy stop || true
cp -f /tmp/caddy-forwardproxy-naive/caddy /usr/bin/caddy 2>/dev/null || cp -f /tmp/caddy /usr/bin/caddy
chmod +x /usr/bin/caddy

# 部署伪装静态页面
echo
echo -e "${yellow}部署伪装静态页面${none}"
echo "----------------------------------------------------------------"
rm -rf /var/www/xkcdpw-html
git clone -q https://github.com/crazypeace/xkcd-password-generator -b "master" /var/www/xkcdpw-html --depth=1

# 输入主域名
if [[ -z $naive_domain ]]; then
    while :; do
        echo
        echo -e "请输入一个 ${magenta}主域名${none} (用于默认证书/回退)"
        read -rp "(例如: mydomain.com): " naive_domain
        [[ -z "$naive_domain" ]] && error && continue
        echo -e "${yellow}主域名 Domain = ${cyan}${naive_domain}${none}"
        break
    done
fi

# 输入独立的 V4 / V6 子域名
if [[ -z $v4_domain ]]; then
    echo
    read -rp "$(echo -e "请输入 ${magenta}IPv4 节点专用域名${none} (直接回车默认使用 ${cyan}${naive_domain}${none}): ")" v4_domain
    v4_domain=${v4_domain:-$naive_domain}
    echo -e "${yellow}IPv4 域名 = ${cyan}${v4_domain}${none}"
fi

if [[ -z $v6_domain ]]; then
    echo
    read -rp "$(echo -e "请输入 ${magenta}IPv6 节点专用域名${none} (直接回车默认使用 ${cyan}${naive_domain}${none}): ")" v6_domain
    v6_domain=${v6_domain:-$naive_domain}
    echo -e "${yellow}IPv6 域名 = ${cyan}${v6_domain}${none}"
fi

# 校验域名解析 (检查 V4 域名的 A 记录 与 V6 域名的 AAAA 记录)
a_record=$(curl -sH 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=${v4_domain}&type=A" | jq -r '.Answer[]? | select(.type==1) | .data' | head -n1)
aaaa_record=$(curl -sH 'accept: application/dns-json' "https://cloudflare-dns.com/dns-query?name=${v6_domain}&type=AAAA" | jq -r '.Answer[]? | select(.type==28) | .data' | head -n1)

echo
echo -e "${yellow}域名解析检测${none}"
echo "----------------------------------------------------------------"
echo -e "本机公网 IPv4: ${cyan}${IPv4:-无}${none} | ${v4_domain} A 记录: ${cyan}${a_record:-无}${none}"
echo -e "本机公网 IPv6: ${cyan}${IPv6:-无}${none} | ${v6_domain} AAAA 记录: ${cyan}${aaaa_record:-无}${none}"

v4_ok=0
v6_ok=0
[[ -n "$IPv4" && "$a_record" == "$IPv4" ]] && v4_ok=1
[[ -n "$IPv6" && "$aaaa_record" == "$IPv6" ]] && v6_ok=1

if [[ $v4_ok -eq 0 && $v6_ok -eq 0 ]]; then
    _red "警告: V4/V6 域名解析尚未匹配本机公网 IP（若使用 Cloudflare，请确保为「仅限 DNS / 灰云」）。"
    echo -e "是否仍继续写入配置并申请证书？[y/N]"
    read -rp "> " continue_anyway
    [[ ! "$continue_anyway" =~ ^[yY]$ ]] && exit 1
else
    [[ $v4_ok -eq 1 ]] && _green "IPv4 域名 (${v4_domain}) 解析匹配！"
    [[ $v6_ok -eq 1 ]] && _green "IPv6 域名 (${v6_domain}) 解析匹配！"
fi

# 输入端口
if [[ -z $naive_port ]]; then
    default=443
    while :; do
        echo
        echo -e "请输入 ${yellow}端口${none} [${magenta}1-65535${none}]，不能选择 ${magenta}80${none} 端口"
        read -rp "$(echo -e "(默认端口 Port: ${cyan}${default}${none}): ")" naive_port
        [[ -z "$naive_port" ]] && naive_port=$default
        case $naive_port in
            80)
                echo "不能选择 80 端口！"
                error
                ;;
            [1-9]|[1-9][0-9]|[1-9][0-9][0-9]|[1-9][0-9][0-9][0-9]|[1-5][0-9][0-9][0-9][0-9]|6[0-4][0-9][0-9][0-9]|65[0-4][0-9][0-9]|655[0-3][0-5])
                echo -e "${yellow}端口 Port = ${cyan}${naive_port}${none}"
                break
                ;;
            *)
                error
                ;;
        esac
    done
fi

# 输入用户名
if [[ -z $naive_user ]]; then
    random_user=$(openssl rand -hex 8)
    echo
    read -rp "$(echo -e "请输入 ${magenta}用户名${none} (默认: ${cyan}${random_user}${none}): ")" naive_user
    naive_user=${naive_user:-$random_user}
    echo -e "${yellow}用户名 Username = ${cyan}${naive_user}${none}"
fi

# 输入密码
if [[ -z $naive_pass ]]; then
    random_pass=$(openssl rand -hex 8)
    echo
    read -rp "$(echo -e "请输入 ${magenta}密码${none} (默认: ${cyan}${random_pass}${none}): ")" naive_pass
    naive_pass=${naive_pass:-$random_pass}
    echo -e "${yellow}密码 Password = ${cyan}${naive_pass}${none}"
fi

# 拼接 Caddy 站点域名列表（去重）
site_hosts=":${naive_port}"
for d in "$naive_domain" "$v4_domain" "$v6_domain"; do
    if [[ -n "$d" ]] && [[ ",${site_hosts}," != *",${d}:${naive_port},"* ]]; then
        site_hosts="${site_hosts}, ${d}:${naive_port}"
    fi
done

# 写入 Caddyfile
echo
echo -e "${yellow}修改 /etc/caddy/Caddyfile${none}"
echo "----------------------------------------------------------------"
mkdir -p /etc/caddy
touch /etc/caddy/Caddyfile

begin_line=$(awk "/_naive_config_begin_/{print NR}" /etc/caddy/Caddyfile | head -n1)
end_line=$(awk "/_naive_config_end_/{print NR}" /etc/caddy/Caddyfile | head -n1)
if [[ -n $begin_line && -n $end_line ]]; then
    sed -i "${begin_line},${end_line}d" /etc/caddy/Caddyfile
fi

cat > /tmp/caddy_naive_config.txt << EOF
# _naive_config_begin_
{
  order forward_proxy first
}
${site_hosts} {
  tls e16d9cb045d7@gmail.com
  forward_proxy {
    basic_auth ${naive_user} ${naive_pass}
    hide_ip
    hide_via
    probe_resistance
  }
  file_server {
    root /var/www/xkcdpw-html
  }
}
# _naive_config_end_
EOF

sed -i '0r /tmp/caddy_naive_config.txt' /etc/caddy/Caddyfile

# 启动 Caddy
echo
echo -e "${yellow}启动 NaïveProxy 服务端 (Caddy)${none}"
echo "----------------------------------------------------------------"
systemctl restart caddy || service caddy restart

# ==============================================================================
# 生成 V4 / V6 节点信息、naive:// 与 Throne 分享链接及客户端配置文件
# ==============================================================================
OUT_DIR="/etc/naive-client"
mkdir -p "$OUT_DIR"

MIHOMO_FILE="${OUT_DIR}/naive-client.yaml"
SINGBOX_FILE="${OUT_DIR}/naive-singbox.json"
SUMMARY_FILE="/root/_naive_url_"

urlencode() {
    jq -rn --arg v "$1" '$v|@uri'
}

# naive:// 分享链接 (v2rayN 等兼容)
make_naive_url() {
    local host="$1"
    local port="$2"
    local sni="$3"
    local remark="$4"
    local u_enc p_enc sni_enc rmk_enc
    u_enc=$(urlencode "$naive_user")
    p_enc=$(urlencode "$naive_pass")
    sni_enc=$(urlencode "$sni")
    rmk_enc=$(urlencode "$remark")
    printf "naive://%s:%s@%s:%s?sni=%s#%s" "$u_enc" "$p_enc" "$host" "$port" "$sni_enc" "$rmk_enc"
}

# Throne 分享链接 (naive+https:// 格式)
make_throne_url() {
    local host="$1"
    local port="$2"
    local sni="$3"
    local remark="$4"
    local u_enc p_enc sni_enc rmk_enc
    u_enc=$(urlencode "$naive_user")
    p_enc=$(urlencode "$naive_pass")
    sni_enc=$(urlencode "$sni")
    rmk_enc=$(urlencode "$remark")
    printf "naive+https://%s:%s@%s:%s?sni=%s#%s" "$u_enc" "$p_enc" "$host" "$port" "$sni_enc" "$rmk_enc"
}

# 生成 Clash Meta (mihomo) YAML 文件
{
    echo "proxies:"
    if [[ -n "$IPv4" ]]; then
        cat <<EOF
  - name: "Naive-IPv4-${v4_domain}"
    type: naive
    server: ${v4_domain}
    port: ${naive_port}
    username: "${naive_user}"
    password: "${naive_pass}"
    sni: ${v4_domain}
    udp: true
EOF
    fi
    if [[ -n "$IPv6" ]]; then
        cat <<EOF
  - name: "Naive-IPv6-${v6_domain}"
    type: naive
    server: ${v6_domain}
    port: ${naive_port}
    username: "${naive_user}"
    password: "${naive_pass}"
    sni: ${v6_domain}
    udp: true
EOF
    fi
    if [[ -z "$IPv4" && -z "$IPv6" ]]; then
        cat <<EOF
  - name: "Naive-${naive_domain}"
    type: naive
    server: ${naive_domain}
    port: ${naive_port}
    username: "${naive_user}"
    password: "${naive_pass}"
    sni: ${naive_domain}
    udp: true
EOF
    fi
} > "$MIHOMO_FILE"

# 构建 sing-box outbounds 与选择器成员
sb_outbounds_json=""
sb_selector_items=""
append_sb_item() {
    local tag="$1"
    local srv="$2"
    local prt="$3"
    local sni="$4"

    local entry
    entry=$(cat <<EOF
    {
      "type": "naive",
      "tag": "${tag}",
      "server": "${srv}",
      "server_port": ${prt},
      "username": "${naive_user}",
      "password": "${naive_pass}",
      "tls": {
        "enabled": true,
        "server_name": "${sni}"
      }
    }
EOF
)
    if [[ -z "$sb_outbounds_json" ]]; then
        sb_outbounds_json="$entry"
        sb_selector_items="\"${tag}\""
    else
        sb_outbounds_json="${sb_outbounds_json},
${entry}"
        sb_selector_items="${sb_selector_items}, \"${tag}\""
    fi
}

[[ -n "$IPv4" ]] && append_sb_item "naive-v4" "$v4_domain" "$naive_port" "$v4_domain"
[[ -n "$IPv6" ]] && append_sb_item "naive-v6" "$v6_domain" "$naive_port" "$v6_domain"
[[ -z "$sb_outbounds_json" ]] && append_sb_item "naive-main" "$naive_domain" "$naive_port" "$naive_domain"

# 生成完整可独立运行的 sing-box 客户端模板文件
cat > "$SINGBOX_FILE" <<EOF
{
  "log": {
    "level": "info",
    "timestamp": true
  },
  "dns": {
    "servers": [
      {
        "tag": "dns-remote",
        "address": "https://1.1.1.1/dns-query",
        "detour": "proxy"
      },
      {
        "tag": "dns-local",
        "address": "223.5.5.5",
        "detour": "direct"
      }
    ],
    "rules": [
      {
        "outbound": ["any"],
        "server": "dns-local"
      }
    ],
    "strategy": "prefer_ipv4"
  },
  "inbounds": [
    {
      "type": "mixed",
      "tag": "mixed-in",
      "listen": "127.0.0.1",
      "listen_port": 10808,
      "sniff": true
    },
    {
      "type": "tun",
      "tag": "tun-in",
      "interface_name": "singbox-tun0",
      "address": [
        "172.19.0.1/30",
        "fdfe:dcba:9876::1/126"
      ],
      "auto_route": true,
      "strict_route": true,
      "stack": "mixed",
      "sniff": true
    }
  ],
  "outbounds": [
    {
      "type": "selector",
      "tag": "proxy",
      "outbounds": [${sb_selector_items}]
    },
${sb_outbounds_json},
    {
      "type": "direct",
      "tag": "direct"
    },
    {
      "type": "block",
      "tag": "block"
    }
  ],
  "route": {
    "rules": [
      {
        "protocol": "dns",
        "outbound": "dns-remote"
      },
      {
        "ip_is_private": true,
        "outbound": "direct"
      }
    ],
    "final": "proxy",
    "auto_detect_interface": true
  }
}
EOF

if command -v jq >/dev/null 2>&1; then
    jq . "$SINGBOX_FILE" > "${SINGBOX_FILE}.tmp" && mv "${SINGBOX_FILE}.tmp" "$SINGBOX_FILE"
fi

# 终端与汇总文件输出（不包含 YAML/JSON 详细内容）
{
    echo "=========================================="
    echo "NaïveProxy 节点信息 (V4 / V6)"
    echo "=========================================="
    echo "主域名     : ${naive_domain}"
    echo "V4 域名    : ${v4_domain}"
    echo "V6 域名    : ${v6_domain}"
    echo "端口 (Port): ${naive_port}"
    echo "用户名     : ${naive_user}"
    echo "密码       : ${naive_pass}"
    echo ""

    if [[ -n "$IPv4" ]]; then
        v4_naive_url=$(make_naive_url "$v4_domain" "$naive_port" "$v4_domain" "Naive-V4-${v4_domain}")
        v4_throne_url=$(make_throne_url "$v4_domain" "$naive_port" "$v4_domain" "Naive-V4-${v4_domain}")
        echo "[IPv4 节点]"
        echo "  本机 IPv4    : ${IPv4}"
        echo "  节点域名     : ${v4_domain}"
        echo "  naive:// 链接: ${v4_naive_url}"
        echo "  Throne 链接  : ${v4_throne_url}"
        echo ""
    fi

    if [[ -n "$IPv6" ]]; then
        v6_naive_url=$(make_naive_url "$v6_domain" "$naive_port" "$v6_domain" "Naive-V6-${v6_domain}")
        v6_throne_url=$(make_throne_url "$v6_domain" "$naive_port" "$v6_domain" "Naive-V6-${v6_domain}")
        echo "[IPv6 节点]"
        echo "  本机 IPv6    : ${IPv6}"
        echo "  节点域名     : ${v6_domain}"
        echo "  naive:// 链接: ${v6_naive_url}"
        echo "  Throne 链接  : ${v6_throne_url}"
        echo ""
    fi

    echo "=========================================="
    echo "客户端配置文件路径"
    echo "=========================================="
    echo "Clash Meta (mihomo) YAML : ${MIHOMO_FILE}"
    echo "sing-box 完整 JSON 模板  : ${SINGBOX_FILE}"
    echo "节点汇总文件             : ${SUMMARY_FILE}"
    echo ""
} | tee "$SUMMARY_FILE"

# 单独打印二维码（终端展示）
if [[ -n "$IPv4" ]]; then
    v4_naive_url=$(make_naive_url "$v4_domain" "$naive_port" "$v4_domain" "Naive-V4-${v4_domain}")
    echo -e "${yellow}IPv4 二维码 (naive://):${none}"
    qrencode -t ANSIUTF8 "$v4_naive_url" 2>/dev/null || true
fi
if [[ -n "$IPv6" ]]; then
    v6_naive_url=$(make_naive_url "$v6_domain" "$naive_port" "$v6_domain" "Naive-V6-${v6_domain}")
    echo -e "${yellow}IPv6 二维码 (naive://):${none}"
    qrencode -t ANSIUTF8 "$v6_naive_url" 2>/dev/null || true
fi

echo
echo -e "${green}部署完成！所有配置已保存至 ${cyan}${OUT_DIR}${none} 与 ${cyan}${SUMMARY_FILE}${none}${none}"