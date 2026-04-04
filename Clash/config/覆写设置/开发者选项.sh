#!/bin/sh
. /usr/share/openclash/ruby.sh
. /usr/share/openclash/log.sh
. /lib/functions.sh

# This script is called by /etc/init.d/openclash
# Add your custom overwrite scripts here, they will be take effict after the OpenClash own srcipts

LOG_OUT "Tip: Start Running Custom Overwrite Scripts..."
LOGTIME=$(echo $(date "+%Y-%m-%d %H:%M:%S"))
LOG_FILE="/tmp/openclash.log"
#Config Path
CONFIG_FILE="$1"
# 使用 Ruby 编辑 YAML 文件的函数
ruby_edit() {
  local config_path=$1
  local key_name=$2
  local value=$3
  echo "[$LOGTIME] 正在编辑 $config_path:" | tee -a "$LOG_FILE"
  ruby -ryaml -e "
  begin
    yaml = YAML.load_file(ARGV[0], aliases: true)
    yaml${key_name} = ${value}
    File.open(ARGV[0], 'w') {|f| f.write(yaml.to_yaml)}
  rescue Exception => e
    STDERR.puts "错误：" + e.message
    # STDERR.puts e.backtrace.join('\n')
    exit 1
  end
  " "$config_path" 2>>"$LOG_FILE" # 将 Ruby 的标准错误追加到日志文件中
  if [ $? -eq 0 ]; then
    echo "[$LOGTIME] 将 $key_name 设置为 $value 成功" | tee -a "$LOG_FILE"
  else
    echo "[$LOGTIME] 设置 $key_name 失败，请检查错误信息。" | tee -a "$LOG_FILE"
    exit 1 # 终止整个脚本
  fi
}

# 创建 nameserver-policy 并赋值
#ruby_edit "$CONFIG_FILE" "['dns']['nameserver-policy']" "{'geosite:geolocation-!cn' => ['tls://8.8.4.4', 'https://1.0.0.1/dns-query'], 'geosite:cn,private' => ['https://dns.alidns.com/dns-query']}"
#ruby_edit "$CONFIG_FILE" "['dns']['nameserver-policy']" "{'geosite:cn,private' => ['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query']}"
# 添加 proxy-server-nameserver 并赋值
ruby_edit "$CONFIG_FILE" "['dns']['proxy-server-nameserver']" "['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query']"
#ruby_edit "$CONFIG_FILE" "['dns']['direct-nameserver']" "['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query']"
#ruby_edit "$CONFIG_FILE" "['dns']['direct-nameserver-follow-policy']" "false"
#ruby_edit "$CONFIG_FILE" "['dns']['proxy-server-nameserver']" "['223.5.5.5']"
#ruby_edit "$CONFIG_FILE" "['dns']['prefer-h3']" "true"
#ruby_edit "$CONFIG_FILE" "['tun']['mtu']" "1500"
#ruby_edit "$CONFIG_FILE" "['dns']['cache-algorithm']" "'arc'"
#ruby_edit "$CONFIG_FILE" "['disable-keep-alive']" "false"
ruby_edit "$CONFIG_FILE" "['keep-alive-interval']" "60"
#ruby_edit "$CONFIG_FILE" "['keep-alive-idle']" "600"

# 定义要删除的规则，使用一个字符串变量
rules_to_remove="DOMAIN-SUFFIX,cloudfront.net,🎬 EmbyProxy"
# rules_to_remove="DOMAIN-SUFFIX,aaa.net,🎬 EmbyProxy;DOMAIN-SUFFIX,bbb.net,🎬 EmbyProxy;"


# 删除规则文件指定规则
check_and_remove_specified_rules() {
  local rule_dir=$1
  echo "[$LOGTIME] 正在检查目录 $rule_dir 中需要删除的规则" | tee -a "$LOG_FILE"

  # 遍历目录下所有的 yaml 和 txt 文件
  for file in "$rule_dir"/*.yaml "$rule_dir"/*.txt; do
    if [ -f "$file" ]; then
      local filename=$(basename "$file")
      local file_modified=false

      # 循环处理每个规则
      echo "$rules_to_remove" | tr ';' '\n' | while IFS= read -r rule; do
        if grep -qF "$rule" "$file"; then
          echo "[$LOGTIME] 在文件 $filename 发现并正在删除规则 '$rule'..." | tee -a "$LOG_FILE"
          sed -i "/$rule/d" "$file"
          file_modified=true
        fi
      done

      if [ "$file_modified" = true ]; then
        echo "[$LOGTIME] 文件 $filename 的规则已删除。" | tee -a "$LOG_FILE"
      fi
    fi
  done

  echo "[$LOGTIME] 检查并修改操作完成" | tee -a "$LOG_FILE"
}

# 调用函数删除规则文件指定规则
check_and_remove_specified_rules "/etc/openclash/rule_provider"
# 检查规则文件 为IP-CIDR 规则追加no-resolve
check_and_append_no_resolve() {
    local rule_dir=$1
    echo "[$LOGTIME] 正在检查目录 $rule_dir 中的no-resolve" | tee -a "$LOG_FILE"
    
    # 列出并处理所有 yaml 和 txt 文件
    for file in "$rule_dir"/*.yaml "$rule_dir"/*.txt; do
        if [ -f "$file" ]; then
            local filename=$(basename "$file")
            
            local changes=$(sed -n '/^[^#]*\(IP-CIDR\|IP-CIDR6\)/ { /no-resolve/!p }' "$file")
            if [ -n "$changes" ]; then
                echo "正在处理文件: $filename" | tee -a "$LOG_FILE"

                # 记录修改前的行
                sed -n '/^[^#]*\(IP-CIDR\|IP-CIDR6\)/ { /no-resolve/!p }' "$file" | awk -v filename="$filename" '{print filename ":" NR " 修改前: " $0}' | tee -a "$LOG_FILE"

                # 执行就地修改并标记
                sed -i -E '/^[^#]*(IP-CIDR|IP-CIDR6)/ {
                    /no-resolve([ ]*#|$)/! {
                        # 添加no-resolve，并在其后添加NEED_RESOLVE标记，同时处理注释前的空格
                        s/([ ]*)(#[^#]*)?$/,no-resolve\1\2 #NEED_RESOLVE/;
                        # 如果存在注释且注释前无空格，则确保添加一个空格
                        s/(no-resolve)(#)/\1 \2/;
                        # 如果存在注释且注释前有空格，则保持这些空格
                        s/(no-resolve)([ ]+)(#)/\1\2\3/;
                    }
                }' "$file"


                # 记录修改后的行，同时去除 #NEED_RESOLVE 标记
                sed -n '/#NEED_RESOLVE$/p' "$file" | awk -v filename="$filename" '{sub(/ #NEED_RESOLVE$/, ""); print filename ":" NR " 修改后: " $0}' | tee -a "$LOG_FILE"
                # 移除所有的 #NEED_RESOLVE 标记
                sed -i 's/ #NEED_RESOLVE//' "$file"
                
                echo "文件 $filename 已更新。" | tee -a "$LOG_FILE"
            fi
        fi
    done

    echo "[$LOGTIME] 检查并修改操作完成" | tee -a "$LOG_FILE"
}

# 调用函数为规则文件的IP-CIDR 规则追加 ',no-resolve'
check_and_append_no_resolve "/etc/openclash/rule_provider"


# 检查配置文件 为IP-CIDR 规则追加no-resolve
append_no_resolve() {
  local config_path=$1
  echo "[$LOGTIME] 正在检查并为需要的 IP-CIDR 规则追加 ',no-resolve'" | tee -a "$LOG_FILE"
  
  ruby -ryaml -e '
    require "yaml"
    yaml = YAML.load_file(ARGV[0] , aliases: true)
    need_update = false
    yaml["rules"].each_with_index do |rule, index|
      if (rule.include?("IP-CIDR") || rule.include?("IP-CIDR6")) && !rule.include?("no-resolve")
        original_rule = rule.clone
        updated_rule = rule + ",no-resolve"
        yaml["rules"][index] = updated_rule
        puts "修改前: #{original_rule} 修改后: #{updated_rule}"
        need_update = true
      end
    end

    File.open(ARGV[0], "w") { |f| f.write(yaml.to_yaml) } if need_update
  ' "$config_path" | while read -r line; do
    echo "[$LOGTIME] $line" | tee -a "$LOG_FILE"
  done
  
  if [ $? -eq 0 ]; then
    echo "[$LOGTIME] IP-CIDR 规则的检查和更新已完成" | tee -a "$LOG_FILE"
  else
    echo "[$LOGTIME] 在更新 IP-CIDR 规则时发生错误" | tee -a "$LOG_FILE"
  fi
}

# 调用函数为配置文件的IP-CIDR 规则追加 ',no-resolve'
append_no_resolve "$CONFIG_FILE"

    #Simple Demo:
    #Key Overwrite Demo
    #1--config path
    #2--key name
    #3--value
    #ruby_edit "$CONFIG_FILE" "['redir-port']" "7892"
    #ruby_edit "$CONFIG_FILE" "['secret']" "123456"
    #ruby_edit "$CONFIG_FILE" "['dns']['enable']" "true"
    #ruby_edit "$CONFIG_FILE" "['dns']['proxy-server-nameserver']" "['https://doh.pub/dns-query','https://223.5.5.5:443/dns-query']"

    #Hash Overwrite Demo
    #1--config path
    #2--key name
    #3--hash type value
    #ruby_edit "$CONFIG_FILE" "['dns']['nameserver-policy']" "{'+.msftconnecttest.com'=>'114.114.114.114', '+.msftncsi.com'=>'114.114.114.114', 'geosite:gfw'=>['https://dns.cloudflare.com/dns-query', 'https://dns.google/dns-query#ecs=1.1.1.1/24&ecs-override=true'], 'geosite:cn'=>['114.114.114.114'], 'geosite:geolocation-!cn'=>['https://dns.cloudflare.com/dns-query', 'https://dns.google/dns-query#ecs=1.1.1.1/24&ecs-override=true']}"
    #ruby_edit "$CONFIG_FILE" "['sniffer']" "{'enable'=>true, 'parse-pure-ip'=>true, 'force-domain'=>['+.netflix.com', '+.nflxvideo.net', '+.amazonaws.com', '+.media.dssott.com'], 'skip-domain'=>['+.apple.com', 'Mijia Cloud', 'dlg.io.mi.com', '+.oray.com', '+.sunlogin.net'], 'sniff'=>{'TLS'=>nil, 'HTTP'=>{'ports'=>[80, '8080-8880'], 'override-destination'=>true}}}"

    #Map Edit Demo
    #1--config path
    #2--map name
    #3--key name
    #4--sub key name
    #5--value
    #ruby_map_edit "$CONFIG_FILE" "['proxy-providers']" "HK" "['url']" "http://test.com"

    #Hash Merge Demo
    #1--config path
    #2--key name
    #3--hash
    #ruby_merge_hash "$CONFIG_FILE" "['proxy-providers']" "'TW'=>{'type'=>'http', 'path'=>'./proxy_provider/TW.yaml', 'url'=>'https://gist.githubusercontent.com/raw/tw_clash', 'interval'=>3600, 'health-check'=>{'enable'=>true, 'url'=>'http://cp.cloudflare.com/generate_204', 'interval'=>300}}"
    #ruby_merge_hash "$CONFIG_FILE" "['rule-providers']" "'Reject'=>{'type'=>'http', 'behavior'=>'classical', 'url'=>'https://testingcf.jsdelivr.net/gh/dler-io/Rules@main/Clash/Provider/Reject.yaml', 'path'=>'./rule_provider/Reject', 'interval'=>86400}"

    #Array Edit Demo
    #1--config path
    #2--key name
    #3--match key name
    #4--match key value
    #5--target key name
    #6--target key value
    #ruby_arr_edit "$CONFIG_FILE" "['proxy-groups']" "['name']" "Proxy" "['type']" "Smart"
    #ruby_arr_edit "$CONFIG_FILE" "['dns']['nameserver']" "" "114.114.114.114" "" "119.29.29.29"

    #Array Insert Value Demo:
    #1--config path
    #2--key name
    #3--position(start from 0, end with -1)
    #4--value
    #ruby_arr_insert "$CONFIG_FILE" "['dns']['nameserver']" "0" "114.114.114.114"

    #Array Insert Hash Demo:
    #1--config path
    #2--key name
    #3--position(start from 0, end with -1)
    #4--hash
    #ruby_arr_insert_hash "$CONFIG_FILE" "['proxy-groups']" "0" "{'name'=>'Disney', 'type'=>'select', 'disable-udp'=>false, 'use'=>['TW', 'SG', 'HK']}"
    #ruby_arr_insert_hash "$CONFIG_FILE" "['proxies']" "0" "{'name'=>'HKG 01', 'type'=>'ss', 'server'=>'cc.hd.abc', 'port'=>'12345', 'cipher'=>'aes-128-gcm', 'password'=>'123456', 'udp'=>true, 'plugin'=>'obfs', 'plugin-opts'=>{'mode'=>'http', 'host'=>'microsoft.com'}}"
    #ruby_arr_insert_hash "$CONFIG_FILE" "['listeners']" "0" "{'name'=>'name', 'type'=>'shadowsocks', 'port'=>'12345', 'listen'=>'0.0.0.0', 'rule'=>'sub-rule-1', 'proxy'=>'proxy'}"

    #Array Insert Other Array Demo:
    #1--config path
    #2--key name
    #3--position(start from 0, end with -1)
    #4--array
    #ruby_arr_insert_arr "$CONFIG_FILE" "['dns']['proxy-server-nameserver']" "0" "['https://doh.pub/dns-query','https://223.5.5.5:443/dns-query']"

    #Array Insert From Yaml File Demo:
    #1--config path
    #2--key name
    #3--position(start from 0, end with -1)
    #4--value file path
    #5--value key name in #4 file
    #ruby_arr_add_file "$CONFIG_FILE" "['dns']['fallback-filter']['ipcidr']" "0" "/etc/openclash/custom/openclash_custom_fallback_filter.yaml" "['fallback-filter']['ipcidr']"

    #Delete Array Value Demo:
    #1--config path
    #2--key name
    #3--value
    #ruby_delete "$CONFIG_FILE" "['dns']['nameserver']" "114.114.114.114"

    #Delete Key Demo:
    #1--config path
    #2--key name
    #3--key name
    #ruby_delete "$CONFIG_FILE" "['dns']" "nameserver"
    #ruby_delete "$CONFIG_FILE" "" "dns"

    #Ruby Script Demo:
    #ruby -ryaml -rYAML -I "/usr/share/openclash" -E UTF-8 -e "
    #   begin
    #      Value = YAML.load_file('$CONFIG_FILE');
    #   rescue Exception => e
    #      puts '${LOGTIME} Error: Load File Failed,【' + e.message + '】';
    #   end;

        #General
    #   begin
    #   Thread.new{
    #      Value['redir-port']=7892;
    #      Value['tproxy-port']=7895;
    #      Value['port']=7890;
    #      Value['socks-port']=7891;
    #      Value['mixed-port']=7893;
    #   }.join;

    #   rescue Exception => e
    #      puts '${LOGTIME} Error: Set General Failed,【' + e.message + '】';
    #   ensure
    #      File.open('$CONFIG_FILE','w') {|f| YAML.dump(Value, f)};
    #   end" 2>/dev/null >> $LOG_FILE

exit 0
