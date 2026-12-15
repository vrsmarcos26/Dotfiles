#!/bin/bash
# AUTOR: vrsmarcos26
# FUNCAO: Instalar Apps, Restaurar Configs e Aplicar Temas (3 Modos)

# --- TRAVA DE SEGURANCA: NAO RODAR COMO ROOT ---
if [ "$EUID" -eq 0 ]; then
  echo -e "${RED}ERRO: Nao rode este script como sudo/root!${NC}"
  echo "Rode apenas: ./setup.sh"
  echo "O script pedira a senha quando necessario."
  exit 1
fi

# --- CORES ---
RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${CYAN}>>> INICIANDO SETUP FEDORA OS...${NC}"

# ==============================================================================
# 0. TIMESHIFT - BACKUP DE SEGURANCA
# ==============================================================================
verificar_timeshift() {
    echo -e "${YELLOW}>>> Atualizando pacotes...${NC}"
    sudo dnf upgrade --refresh -y

    if ! command -v timeshift &> /dev/null; then
        echo "Instalando TimeShift..."
        sudo dnf install timeshift -y
    fi

    echo -e "${RED}================================================================="
    echo " ⚠️  ATENÇÃO: CONFIGURAÇÃO DE SEGURANÇA NECESSÁRIA  ⚠️"
    echo "=================================================================${NC}"
    echo "O TimeShift foi instalado. Antes de continuar o script, abra-o"
    echo "no menu e configure EXATAMENTE assim para garantir reversão:"
    echo ""
    echo "1. Tipo de Snapshot: RSYNC"
    echo "2. Localização: Selecione seu disco principal (ou externo)"
    echo "3. Agendamento:"
    echo "   [x] Semanalmente (Manter 2)"
    echo "   [x] Diariamente  (Manter 3)"
    echo "   [x] Parar emails do cron (Stop cron emails)"
    echo "4. Usuários (Users) / Filtros:"
    echo "   [x] Incluir/Excluir arquivos root (Padrão)"
    echo "   [x] Incluir diretório /home/$USER (Incluir arquivos ocultos)"
    echo ""
    echo "5. CLIQUE EM 'CRIAR' PARA FAZER O SNAPSHOT DE AGORA!"
    echo "================================================================="
    echo ""

    while true; do
        read -r -p "Voce configurou o TimeShift e criou o Snapshot inicial? (digite SIM para continuar): " sn
        case "${sn,,}" in
            sim|s|yes|y) break ;;
            *) echo -e "${YELLOW}Por favor, configure o TimeShift e digite SIM para continuar.${NC}" ;;
        esac
    done
    echo -e "${GREEN}>>> Continuando instalacao...${NC}"
}

# ==============================================================================
# 1. FUNCOES DO SISTEMA E CUSTOMIZACOES (MODULARIZADO)
# ==============================================================================

limpar_bloatware() {
    echo -e "${YELLOW}>>> Removendo aplicativos nativos indesejados e LibreOffice...${NC}"
    APPS_TO_REMOVE=(
        "brasero" "evolution" "rhythmbox" "gnome-contacts"
        "gnome-characters" "gnome-weather" "gnome-clocks"
    )
    echo Aplicativos a serem removidos: "${APPS_TO_REMOVE[@]}"

    for app in "${APPS_TO_REMOVE[@]}"; do
        if rpm -q "$app" &> /dev/null; then
            sudo dnf remove -y "$app"
        fi
    done
    
    if rpm -qa 'libreoffice*' | grep -q .; then
        sudo dnf remove -y 'libreoffice*'
    fi

    sudo dnf autoremove -y && sudo dnf clean all
    echo -e "${GREEN}Limpeza concluida!${NC}"
}

configurar_seguranca_dns() {
    echo -e "${YELLOW}>>> Configurando Firewall, Privacidade e DNS Cloudflare...${NC}"
    
    # Firewall (firewalld no Fedora)
    echo -e "${YELLOW}Ativando FIrewall...${NC}"
    if ! command -v firewall-cmd &> /dev/null; then
        sudo dnf install firewalld firewall-config -y
    fi
    
    echo "Ativando Firewall..."
    sudo systemctl enable --now firewalld
    sudo firewall-cmd --set-default-zone=public >/dev/null
    echo -e "${GREEN}Firewall (firewalld) ativo e configurado.${NC}"

    echo ""
    read -r -p "Deseja liberar as portas para GSConnect / KDE Connect no firewall? [S/n]: " resp_connect
    case "${resp_connect,,}" in
        ""|s|sim|y|yes)
            echo "Liberando portas TCP/UDP 1714-1764 no firewalld..."
            sudo firewall-cmd --permanent --add-port=1714-1764/tcp
            sudo firewall-cmd --permanent --add-port=1714-1764/udp
            sudo firewall-cmd --reload
            echo -e "${GREEN}Portas liberadas com sucesso.${NC}"
            ;;
        *)
            echo -e "${YELLOW}Pulando a liberacao de portas.${NC}"
            ;;
    esac
    echo ""

    # Tela de bloqueio e Localizacao
    echo -e "${YELLOW}Verificando protecao de tela e localizacao...${NC}"
    gsettings set org.gnome.desktop.notifications show-in-lock-screen false
    gsettings set org.gnome.system.location enabled false
    echo -e "${GREEN}Proteção de tela ja esta ativa.${NC}"

    # Historico e Lixeira
    echo -e "${YELLOW}Configurando limpeza automática...${NC}"
    echo "Ativando histórico"
    gsettings set org.gnome.desktop.privacy remember-recent-files true
    gsettings set org.gnome.desktop.privacy recent-files-max-age -1
    echo "Ativando remoção automática de arquivos..."
    gsettings set org.gnome.desktop.privacy remove-old-temp-files true
    gsettings set org.gnome.desktop.privacy remove-old-trash-files true
    gsettings set org.gnome.desktop.privacy old-files-age 30
    echo -e "${GREEN}Configurações de Limpeza e Histórico ativadas.${NC}"

    # DNS Cloudflare
    DEFAULT_DEV=$(ip route get 1.1.1.1 | sed -n 's/.*dev \([^\ ]*\).*/\1/p' | head -n1)
    if [ -n "$DEFAULT_DEV" ]; then
        CONN=$(nmcli -t -f NAME,DEVICE connection show --active | grep ":${DEFAULT_DEV}$" | cut -d: -f1 | head -n1)
        if [ -n "$CONN" ]; then
            echo "Interface principal detectada: $DEFAULT_DEV"
            echo "Configurando DNS para a conexão: $CONN"
            sudo nmcli con mod "$CONN" ipv4.dns "1.1.1.1 1.0.0.1"
            sudo nmcli con mod "$CONN" ipv4.ignore-auto-dns yes
            echo "Aplicando alterações..."
            sudo nmcli con up "$CONN"
            echo -e "${GREEN}DNS seguro configurado na conexão principal.${NC}"
        else
            echo -e "${RED}Erro: Não foi possível identificar o nome da conexão para a interface $DEFAULT_DEV.${NC}"
        fi
    else
        echo -e "${RED}Nenhuma rota para a internet encontrada. Pulei a configuração de DNS.${NC}"
    fi
}

# ==========================================================================
# ⚙️ 2. ATUALIZACOES E AUTOMACOES (FEDORA)
# ==========================================================================

configurar_atualizacoes_repos() {
    echo -e "${YELLOW}>>> Configurando repositorios, DNF e Atualizacoes Automaticas...${NC}"

    # 1. Otimizar DNF (espelho mais rapido + downloads paralelos)
    if grep -q "^fastestmirror=" /etc/dnf/dnf.conf; then
        echo -e "${GREEN}Otimizações do DNF já estão configuradas.${NC}"
    else
        echo -e "${YELLOW}[!] Otimizando DNF (fastestmirror e max_parallel_downloads)...${NC}"
        sudo cp /etc/dnf/dnf.conf /etc/dnf/dnf.conf.backup
        cat <<EOF | sudo tee -a /etc/dnf/dnf.conf >/dev/null
fastestmirror=True
max_parallel_downloads=10
defaultyes=True
EOF
        echo -e "${GREEN}DNF otimizado com sucesso.${NC}"
    fi

    # 2. Habilitar RPM Fusion (Free e Nonfree) - equivalente ao universe/multiverse
    if rpm -q rpmfusion-free-release &>/dev/null && rpm -q rpmfusion-nonfree-release &>/dev/null; then
        echo -e "${GREEN}Repositórios RPM Fusion (Free e Nonfree) já estão ativados.${NC}"
    else
        echo -e "${YELLOW}[!] Ativando RPM Fusion (Free e Nonfree)...${NC}"
        FEDORA_VER=$(rpm -E %fedora)
        sudo dnf install -y \
            "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
            "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm"
        sudo dnf update -y @core
        echo -e "${GREEN}RPM Fusion ativado com sucesso.${NC}"
    fi

    # 3. Garantir Flathub completo (no Fedora vem filtrado por padrao)
    if command -v flatpak &>/dev/null; then
        echo -e "${YELLOW}[!] Garantindo repositório Flathub completo...${NC}"
        sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
        echo -e "${GREEN}Flathub configurado.${NC}"
    fi

    # 4. Atualizacoes automaticas (DNF5 primeiro, com fallback para DNF4 / RHEL)
    local PKG_AUTO=""
    if dnf info dnf5-plugin-automatic &>/dev/null; then
        PKG_AUTO="dnf5-plugin-automatic"
    elif dnf info dnf-automatic &>/dev/null; then
        PKG_AUTO="dnf-automatic"
    fi

    if [ -n "$PKG_AUTO" ]; then
        if ! rpm -q "$PKG_AUTO" &>/dev/null; then
            echo -e "${YELLOW}[!] Instalando $PKG_AUTO...${NC}"
            sudo dnf install -y "$PKG_AUTO"
        fi
    else
        echo -e "${YELLOW}[!] Nenhum pacote de atualização automática (dnf5-plugin-automatic / dnf-automatic) encontrado nos repositórios.${NC}"
    fi

    echo -e "${YELLOW}[!] Configurando /etc/dnf/automatic.conf...${NC}"
    if [ ! -f /etc/dnf/automatic.conf ]; then
        sudo tee /etc/dnf/automatic.conf >/dev/null <<'EOF'
[commands]
upgrade_type = security
download_updates = yes
apply_updates = yes
EOF
    else
        sudo cp /etc/dnf/automatic.conf /etc/dnf/automatic.conf.backup
        for chave in "upgrade_type = security" "download_updates = yes" "apply_updates = yes"; do
            nome_chave="${chave%% *}"
            if grep -qE "^${nome_chave}\s*=" /etc/dnf/automatic.conf; then
                sudo sed -i "s|^${nome_chave}\s*=.*|${chave}|" /etc/dnf/automatic.conf
            else
                echo "$chave" | sudo tee -a /etc/dnf/automatic.conf >/dev/null
            fi
        done
    fi

    local TIMER_AUTO=""
    if systemctl list-unit-files dnf5-automatic.timer &>/dev/null; then
        TIMER_AUTO="dnf5-automatic.timer"
    elif systemctl list-unit-files dnf-automatic.timer &>/dev/null; then
        TIMER_AUTO="dnf-automatic.timer"
    fi

    if [ -n "$TIMER_AUTO" ]; then
        sudo systemctl enable --now "$TIMER_AUTO"
        echo -e "${GREEN}Atualizações automáticas ativadas ($TIMER_AUTO).${NC}"
    else
        echo -e "${YELLOW}[!] Nenhum timer automático (dnf5-automatic.timer / dnf-automatic.timer) encontrado.${NC}"
    fi

    # 5. Notificacao de atualizacoes no GNOME Software (equivalente ao update-notifier)
    if gsettings writable org.gnome.software download-updates &>/dev/null; then
        gsettings set org.gnome.software download-updates true
        gsettings set org.gnome.software download-updates-notify true
        echo -e "${GREEN}[OK] Notificações de atualização do GNOME Software ativadas.${NC}"
    fi

    echo -e "${GREEN}Repositórios e atualizações automáticas configurados!${NC}"
}

# ===========================================================================
# 🧠 DETECÇÃO E INSTALAÇÃO DE HARDWARE E GRUB (A MÁGICA)
# ===========================================================================

configurar_hardware_grub() {
    echo -e "${YELLOW}>>> Analisando Hardware e Configurando GRUB...${NC}"

    CPU_VENDOR=$(awk -F': ' '/vendor_id/ {print $2; exit}' /proc/cpuinfo)
    echo -e "${YELLOW}CPU Encontrada: ${CPU_VENDOR:-Desconhecida}${NC}"

    if [[ "$CPU_VENDOR" == "GenuineIntel" ]]; then
        echo -e "${GREEN}Processador INTEL detectado.${NC}"
        echo "Instalando pacote de microcode (microcode_ctl)..."
        sudo dnf install -y microcode_ctl
    elif [[ "$CPU_VENDOR" == "AuthenticAMD" ]]; then
        echo -e "${GREEN}Processador AMD detectado.${NC}"
        echo "Garantindo linux-firmware atualizado para microcode AMD..."
        sudo dnf install -y linux-firmware
    else
        echo -e "${YELLOW}Fabricante de CPU desconhecido ($CPU_VENDOR). Pulando microcode.${NC}"
    fi

    GPU_INFO=$(lspci | grep -i -E "vga|3d|display")
    echo -e "${YELLOW}GPU Encontrada:${NC}"
    echo "$GPU_INFO"

    if echo "$GPU_INFO" | grep -qi "nvidia"; then
        echo -e "${GREEN}>>> Placa NVIDIA Detectada!${NC}"
        echo "Instalando drivers NVIDIA via RPM Fusion (akmod-nvidia)..."
        sudo dnf install -y akmod-nvidia xorg-x11-drv-nvidia-cuda nvidia-settings
        echo -e "${YELLOW}Aguarde alguns minutos após o reboot para o módulo akmod compilar antes de usar aceleração máxima.${NC}"
    elif echo "$GPU_INFO" | grep -qiE "amd|ati|radeon"; then
        echo -e "${GREEN}>>> Placa AMD (Radeon) Detectada!${NC}"
        echo "Instalando drivers Mesa, Vulkan e suporte 32-bit (i686)..."
        sudo dnf install -y mesa-vulkan-drivers mesa-vulkan-drivers.i686 vulkan-loader vulkan-loader.i686 mesa-dri-drivers mesa-dri-drivers.i686 glx-utils
    elif echo "$GPU_INFO" | grep -qi "intel"; then
        echo -e "${GREEN}>>> Gráficos Integrados Intel Detectados!${NC}"
        echo "Instalando drivers Vulkan e utilitários Mesa..."
        sudo dnf install -y mesa-vulkan-drivers mesa-vulkan-drivers.i686 vulkan-loader glx-utils
        sudo dnf install -y intel-media-driver --setopt=strict=0 || true
    else
        echo -e "${YELLOW}Nenhuma GPU específica identificada via lspci.${NC}"
    fi

    # GRUB Vimix
    echo -e "${YELLOW}>>> Configurando GRUB...${NC}"
    if ! command -v git &>/dev/null; then
        sudo dnf install -y git
    fi

    TEMP_GRUB="/tmp/grub-theme"
    rm -rf "$TEMP_GRUB"
    git clone --depth=1 https://github.com/vinceliuice/grub2-themes.git "$TEMP_GRUB"

    echo "Instalando tema Vimix..."
    (
        cd "$TEMP_GRUB" || exit 1
        sudo ./install.sh -b -t vimix -s 1080p
    )

    echo "Regenerando configuração do GRUB no Fedora..."
    sudo grub2-mkconfig -o /boot/grub2/grub.cfg
    rm -rf "$TEMP_GRUB"

    echo -e "${GREEN}Tema do GRUB configurado!${NC}"
}

configurar_webapps() {
    echo -e "${YELLOW}>>> Criando Web Apps Isolados...${NC}"

    local ICE_ICONS="$HOME/.local/share/ice/icons"
    local ICE_PROFILES="$HOME/.local/share/ice/profiles"
    local SCRIPT_DIR
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    local DOTFILES_LINUX_DIR
    DOTFILES_LINUX_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
    local SOURCE_ICONS="$DOTFILES_LINUX_DIR/icons-web-apps"

    mkdir -p "$ICE_ICONS" "$ICE_PROFILES" "$HOME/.local/share/applications"

    local BROWSER_EXEC=""
    local BROWSER_NAME=""

    if command -v brave-browser &>/dev/null; then
        BROWSER_EXEC="brave-browser"
        BROWSER_NAME="Brave Browser"
    elif command -v google-chrome &>/dev/null; then
        BROWSER_EXEC="google-chrome"
        BROWSER_NAME="Google Chrome"
    elif command -v chromium &>/dev/null; then
        BROWSER_EXEC="chromium"
        BROWSER_NAME="Chromium"
    elif command -v chromium-browser &>/dev/null; then
        BROWSER_EXEC="chromium-browser"
        BROWSER_NAME="Chromium"
    else
        echo -e "${RED}Nenhum navegador compatível (Brave, Chrome ou Chromium) encontrado. Pulando Web Apps.${NC}"
        return 1
    fi

    create_isolated_webapp() {
        local NAME="$1"
        local URL="$2"
        local ICON_FILE="$3"
        local NAME_SLUG="${NAME// /-}"
        local PROFILE_DIR="$ICE_PROFILES/$NAME_SLUG"
        local DESKTOP_FILE="$HOME/.local/share/applications/WebApp-$NAME_SLUG.desktop"
        local FINAL_ICON_PATH="web-browser"

        echo "Criando App Isolado: $NAME ($BROWSER_NAME)..."
        mkdir -p "$PROFILE_DIR"

        if [ -f "$SOURCE_ICONS/$ICON_FILE" ]; then
            cp "$SOURCE_ICONS/$ICON_FILE" "$ICE_ICONS/$ICON_FILE"
            FINAL_ICON_PATH="$ICE_ICONS/$ICON_FILE"
        else
            echo -e "${YELLOW}⚠️ Ícone '$ICON_FILE' não encontrado em '$SOURCE_ICONS'. Usando genérico.${NC}"
        fi

        cat <<EOF > "$DESKTOP_FILE"
[Desktop Entry]
Version=1.0
Name=$NAME
Comment=Web App Isolado ($BROWSER_NAME)
Exec=$BROWSER_EXEC --app="$URL" --class=WebApp-$NAME_SLUG --name=WebApp-$NAME_SLUG --user-data-dir="$PROFILE_DIR"
Terminal=false
Type=Application
Icon=$FINAL_ICON_PATH
Categories=Network;WebBrowser;
StartupWMClass=WebApp-$NAME_SLUG
StartupNotify=true
X-WebApp-Browser=$BROWSER_NAME
X-WebApp-URL=$URL
X-WebApp-Isolated=true
EOF
        chmod +x "$DESKTOP_FILE"
    }

    create_isolated_webapp "Hack The Box" "https://www.hackthebox.com" "HackTheBox.png"
    create_isolated_webapp "TryHackMe" "https://tryhackme.com" "TryHackMe.png"
    create_isolated_webapp "HackingClub" "https://app.hackingclub.com" "HackingClub.png"
    create_isolated_webapp "Notion" "https://notion.so" "Notion.png"

    if command -v update-desktop-database &>/dev/null; then
        update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    fi

    echo -e "${GREEN}Web Apps criados em ~/.local/share/applications!${NC}"
}

configurar_stack_dev_cybersec() {
    echo -e "${YELLOW}>>> Configurando Stack de Dev, CyberSec e Containers...${NC}"

    # 1. Ferramentas CLI de Rede, Pentest e utilitários base no Fedora
    echo "Instalando ferramentas de recon, pacotes e utilitários..."
    sudo dnf install -y nmap wireshark sqlite3 git curl unzip zip

    if getent group wireshark >/dev/null 2>&1; then
        echo "Adicionando '$USER' ao grupo wireshark..."
        sudo usermod -aG wireshark "$USER"
    fi

    # 2. Escolha entre Podman ou Docker
    echo ""
    echo -e "${CYAN}Escolha o motor de containers para o Fedora:${NC}"
    echo "  [1] Podman (Recomendado no Fedora/RHEL - rootless, sem daemon + podman-docker)"
    echo "  [2] Docker Engine tradicional (daemon dockerd + docker-compose)"
    read -r -p "Digite 1 ou 2 [padrão: 1]: " escolha_container

    if [[ "$escolha_container" == "2" ]]; then
        echo -e "${YELLOW}>>> Instalando Docker Engine tradicional...${NC}"
        sudo dnf install -y docker docker-compose
        sudo systemctl enable --now docker
        sudo usermod -aG docker "$USER"
        echo -e "${GREEN}Docker configurado. Reinicie a sessão para usar 'docker' sem sudo.${NC}"
    elif [[ "$escolha_container" == "1" || -z "$escolha_container" ]]; then
        echo -e "${YELLOW}>>> Instalando Podman e compatibilidade com CLI do Docker...${NC}"
        sudo dnf install -y podman podman-compose podman-docker
        systemctl --user enable --now podman.socket
        echo -e "${GREEN}Podman configurado (modo rootless ativo, sem precisar de grupo extra).${NC}"
    else
        echo -e "${RED}Opção inválida ('$escolha_container'). Pulando instalação do motor de containers.${NC}"
    fi

    # 3. Criando pasta de Ferramentas / CTF na Home
    echo "Criando diretório para exploits e ferramentas manuais..."
    local TOOLS_DIR="$HOME/Tools"
    mkdir -p "$TOOLS_DIR"

    # Baixando SQLMap via Git
    if [ ! -d "$TOOLS_DIR/sqlmap" ]; then
        echo "Clonando SQLMap..."
        git clone --depth 1 https://github.com/sqlmapproject/sqlmap.git "$TOOLS_DIR/sqlmap"
    fi

    # 4. Instalando NVM (Gerenciador de Node.js / React)
    if [ ! -d "$HOME/.nvm" ]; then
        echo "Instalando NVM para Node.js..."
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.0/install.sh | bash
    fi

    export NVM_DIR="$HOME/.nvm"
    if [ -s "$NVM_DIR/nvm.sh" ]; then
        # shellcheck disable=SC1091
        \. "$NVM_DIR/nvm.sh"
        nvm install --lts
        nvm use --lts
    fi

    # 5. Instalando SDKMAN! (Gerenciador de Java e Kotlin)
    if [ ! -d "$HOME/.sdkman" ]; then
        echo "Instalando SDKMAN para Java/Kotlin..."
        curl -s "https://get.sdkman.io?rcupdate=false" | bash
    fi

    export SDKMAN_DIR="$HOME/.sdkman"
    if [ -s "$SDKMAN_DIR/bin/sdkman-init.sh" ]; then
        # shellcheck disable=SC1091
        source "$SDKMAN_DIR/bin/sdkman-init.sh"
        sdk install java
        sdk install kotlin
    fi

    echo -e "${GREEN}>>> Stack Dev & CyberSec configurada com sucesso!${NC}"
    echo -e "${YELLOW}Nota: Faça logoff/login (ou reinicie a sessão) para aplicar grupos e variáveis do NVM/SDKMAN no terminal.${NC}"
}

configurar_visual_gnome() {
    echo -e "${YELLOW}>>> Configurando Visual GNOME, Barra de Tarefas e CSS...${NC}"

    # 1. Fastfetch (nativo nos repositórios do Fedora)
    echo "Instalando Fastfetch..."
    sudo dnf install -y fastfetch

    if ! grep -q "fastfetch" "$HOME/.bashrc"; then
        {
            echo ""
            echo "# Iniciando Fastfetch"
            echo "fastfetch"
        } >> "$HOME/.bashrc"
        echo -e "${GREEN}Fastfetch adicionado ao ~/.bashrc.${NC}"
    fi

    echo "Aplicando tema escuro..."
    gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'
    #gsettings set org.gnome.desktop.interface gtk-theme 'ZorinBlue-Dark'
    #gsettings set org.gnome.shell.extensions.user-theme name 'ZorinBlue-Dark'

    echo "Permitindo volume acima de 100%..."
    gsettings set org.gnome.desktop.sound allow-volume-above-100-percent true

    echo "Configurando exibição de data e hora..."
    gsettings set org.gnome.desktop.interface clock-show-date true
    gsettings set org.gnome.desktop.interface clock-show-seconds false
    gsettings set org.gnome.desktop.calendar show-weekdate false
    gsettings set org.gnome.desktop.interface clock-show-weekday false

    # Efeitos 3D e Luz Noturna
    echo "Ativando efeitos 3D..."
    flatpak install -y flathub com.mattjakeman.ExtensionManager

    garantir_gext

    EXTENSOES=(
        "desktop-cube@schneegans.github.com"
        "CoverflowAltTab@palatis.blogspot.com"
    )

    for ext in "${EXTENSOES[@]}"; do
        echo "Instalando $ext..."
        if gext install "$ext"; then
            gnome-extensions enable "$ext" 2>/dev/null || true
            echo -e "${GREEN}[OK] $ext instalado e habilitado.${NC}"
        else
            echo -e "${YELLOW}[!] Não foi possível instalar $ext automaticamente (verifique compatibilidade da versão do GNOME Shell).${NC}"
        fi
    done

    echo "Configurando Luz Noturna..."
    # Ligar luz noturna automaticamente ao anoitecer
    gsettings set org.gnome.settings-daemon.plugins.color night-light-enabled true
    # Automaticamente ao anoitecer
    gsettings set org.gnome.settings-daemon.plugins.color night-light-schedule-automatic true
    # Temperatura para 2700K
    gsettings set org.gnome.settings-daemon.plugins.color night-light-temperature 2700


    echo "Configurando tecla Super (Windows) para abrir o menu..."
    #gsettings set org.gnome.shell.extensions.zorin-menu super-hotkey true
    gsettings set org.gnome.mutter overlay-key 'SUPER_L'
    if command -v powerprofilesctl &>/dev/null; then
        powerprofilesctl set balanced || true
    fi


    echo "Configurando modo de energia para Balanced..."
    powerprofilesctl set balanced

    # Barra de tarefas inferior (Dash to Panel - equivalente ao zorin-taskbar)
    echo "Instalando e configurando barra de tarefas inferior (Dash to Panel)..."
    DTP_UUID="dash-to-panel@jderose9.github.com"
    DTP_SCHEMA_DIR="$HOME/.local/share/gnome-shell/extensions/$DTP_UUID/schemas"

    gext install "$DTP_UUID"
    gnome-extensions enable "$DTP_UUID" 2>/dev/null || true

    # Garante a compilação do schema caso ainda não tenha sido compilado
    if [ -d "$DTP_SCHEMA_DIR" ]; then
        glib-compile-schemas "$DTP_SCHEMA_DIR" 2>/dev/null || true

        dtp_set() {
            if gsettings --schemadir "$DTP_SCHEMA_DIR" writable org.gnome.shell.extensions.dash-to-panel "$1" &>/dev/null; then
                gsettings --schemadir "$DTP_SCHEMA_DIR" set org.gnome.shell.extensions.dash-to-panel "$1" "$2"
            fi
        }

        # Esconder Automaticamente (Intellihide)
        dtp_set intellihide true

        # Margem da barra (inteiro no schema v74+; fallback para panel-margin em versões antigas)
        dtp_set panel-side-margins 4
        dtp_set panel-top-bottom-margins 4
        dtp_set panel-margin 4

        # Arredondamento dos cantos
        dtp_set global-border-radius 5
        # Sobrepor opacidade do tema
        dtp_set trans-use-custom-opacity true
        # Opacidade personalizada (0.0 = totalmente transparente, 1.0 = opaco)
        dtp_set trans-panel-opacity 0.0
        # Posição da barra (BOTTOM, TOP, LEFT, RIGHT)
        dtp_set panel-positions '{"0":"BOTTOM"}'
        # Tamanho dos ícones
        dtp_set panel-sizes '{"0":37}'
        # Comprimento da barra (100 = 100% da largura)
        dtp_set panel-lengths '{"0":100}'
        # Sincronizar layout entre monitores quando houver mais de uma tela
        dtp_set panel-element-positions-monitors-sync true
        # Ordem e visibilidade dos elementos da barra
        dtp_set panel-element-positions '{"0":[
         {"element":"activitiesButton","visible":true,"position":"stackedTL"},
         {"element":"leftBox","visible":true,"position":"centerMonitor"},
         {"element":"showAppsButton","visible":false,"position":"centerMonitor"},
         {"element":"taskbar","visible":true,"position":"centerMonitor"},
         {"element":"centerBox","visible":false,"position":"centerMonitor"},
         {"element":"rightBox","visible":true,"position":"stackedBR"},
         {"element":"systemMenu","visible":true,"position":"stackedBR"},
         {"element":"dateMenu","visible":true,"position":"stackedBR"},
         {"element":"desktopButton","visible":false,"position":"stackedTL"}
        ]}'

        echo -e "${GREEN}Barra de tarefas inferior (Dash to Panel) configurada!${NC}"
    else
        echo -e "${YELLOW}[!] Pasta de schemas do Dash to Panel não encontrada. Verifique se o gext instalou a extensão.${NC}"
    fi

    # CSS Transparencia (tema de usuário no Fedora, sem alterar /usr/share)
    echo "Configurando CSS de transparência para menus do GNOME Shell..."
    THEME_DIR="$HOME/.themes/Marcos-Shell/gnome-shell"
    THEME_CSS="$THEME_DIR/gnome-shell.css"
    mkdir -p "$THEME_DIR"

    cat <<'EOF' > "$THEME_CSS"
/* --- CUSTOMIZACAO DO MARCOS --- */
.popup-menu-boxpointer,
.popup-menu-content,
.popup-menu.panel-menu .popup-menu-content,
.quick-settings,
.quick-settings-grid {
    background-color: rgba(34, 43, 48, 0.45) !important;
    border-color: rgba(255, 255, 255, 0.12) !important;
    box-shadow: 0 6px 12px rgba(0, 0, 0, 0.4) !important;
}
EOF

    # Instala ou habilita a extensão User Themes (disponível nos repositórios do Fedora)
    if ! rpm -q gnome-shell-extension-user-theme &>/dev/null; then
        sudo dnf install -y gnome-shell-extension-user-theme
    fi

    gnome-extensions enable "user-theme@gnome-shell-extensions.gcampax.github.com" 2>/dev/null || true
    gsettings set org.gnome.shell.extensions.user-theme name 'Marcos-Shell' 2>/dev/null || true

    # --- ATALHO CTRL+ALT+T PARA ABRIR O TERMINAL ---
    echo "Configurando atalho Ctrl+Alt+T para o terminal..."
    local TERM_CMD=""
    if command -v ptyxis &>/dev/null; then
        TERM_CMD="ptyxis --new-window"
    elif command -v gnome-terminal &>/dev/null; then
        TERM_CMD="gnome-terminal"
    elif command -v kgx &>/dev/null; then
        TERM_CMD="kgx"
    fi

    if [ -n "$TERM_CMD" ]; then
        local KEY_PATH="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/terminal/"
        local CURRENT_LIST
        CURRENT_LIST=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings)

        if [[ "$CURRENT_LIST" == "@as []" || -z "$CURRENT_LIST" ]]; then
            gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "['$KEY_PATH']"
        elif [[ "$CURRENT_LIST" != *"$KEY_PATH"* ]]; then
            local UPDATED_LIST="${CURRENT_LIST%]*}, '$KEY_PATH']"
            gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "$UPDATED_LIST"
        fi

        gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$KEY_PATH" name "Abrir Terminal"
        gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$KEY_PATH" command "$TERM_CMD"
        gsettings set "org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:$KEY_PATH" binding "<Primary><Alt>t"
        echo -e "${GREEN}Atalho Ctrl+Alt+T configurado ($TERM_CMD)!${NC}"
    fi

}

configurar_navegador_brave() {
    echo -e "${YELLOW}>>> Verificando navegadores instalados e migrando para o Brave...${NC}"

    # 1. Varredura e remocao de navegadores RPM/DNF (ex: Firefox padrao do Fedora)
    NAVEGADORES_RPM=("firefox" "firefox-langpacks" "chromium" "google-chrome-stable")
    for nav in "${NAVEGADORES_RPM[@]}"; do
        if rpm -q "$nav" &>/dev/null; then
            echo "Removendo pacote RPM: $nav..."
            sudo dnf remove -y "$nav"
        fi
    done

    # 2. Varredura e remocao de navegadores Flatpak, caso existam
    NAVEGADORES_FLATPAK=("org.mozilla.firefox" "org.chromium.Chromium" "com.google.Chrome")
    if command -v flatpak &>/dev/null; then
        for app_id in "${NAVEGADORES_FLATPAK[@]}"; do
            if flatpak info "$app_id" &>/dev/null; then
                echo "Removendo Flatpak: $app_id..."
                flatpak uninstall -y --noninteractive "$app_id"
            fi
        done
    fi

    # 3. Instalacao oficial do Brave Browser (nativo via DNF)
    if ! command -v brave-browser &>/dev/null; then
        echo "Adicionando repositorio oficial do Brave..."
        sudo dnf install -y dnf-plugins-core
        sudo dnf config-manager addrepo --from-repofile=https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo --overwrite 2>/dev/null || \
            sudo dnf config-manager --add-repo https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo
        sudo rpm --import https://brave-browser-rpm-release.s3.brave.com/brave-core.asc

        echo "Instalando Brave Browser..."
        sudo dnf install -y brave-browser
    else
        echo -e "${GREEN}[OK] Brave Browser ja esta instalado.${NC}"
    fi

    # Garante que o Zenity permaneça instalado (não seja removido como dependência órfã do Firefox)
    if ! command -v zenity &>/dev/null; then
        sudo dnf install -y zenity
    else
        sudo dnf mark user zenity &>/dev/null || true
    fi

    # 4. Define o Brave como navegador padrao do sistema
    if command -v xdg-settings &>/dev/null && [ -f /usr/share/applications/brave-browser.desktop ]; then
        xdg-settings set default-web-browser brave-browser.desktop 2>/dev/null || true
    fi

    echo -e "${GREEN}Brave Browser instalado e configurado como padrao!${NC}"
}

configurar_wallpapers_hidamari() {
    echo -e "${YELLOW}>>> Configurando Wallpaper estatico (Wallpaper.png) e Hidamari Web...${NC}"

    local WALLPAPER_DIR="$HOME/Pictures/Wallpapers"
    local BACKGROUNDS_DIR="$HOME/.local/share/backgrounds"
    local WEB_WALLPAPER_DIR="$HOME/Videos/Hidamari/chaintech-wallpaper"
    local WEB_WALLPAPER_FILE="$WEB_WALLPAPER_DIR/index.html"
    local CONFIG_DIR="$HOME/.var/app/io.github.jeffshee.Hidamari/config/hidamari"
    local SCRIPT_DIR
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$PWD}")" && pwd)"
    local DOTFILES_LINUX_DIR
    DOTFILES_LINUX_DIR="$(cd "$SCRIPT_DIR/.." 2>/dev/null && pwd || pwd)"

    mkdir -p "$WALLPAPER_DIR" "$BACKGROUNDS_DIR" "$WEB_WALLPAPER_DIR" "$CONFIG_DIR" "$HOME/.config/autostart"

    # Copia wallpapers extras se existirem
    cp "$DOTFILES_LINUX_DIR/Wallpapers/White/"*.png "$WALLPAPER_DIR/" 2>/dev/null || true
    cp "$DOTFILES_LINUX_DIR/Wallpapers/Vermelho/"*.png "$WALLPAPER_DIR/" 2>/dev/null || true

    # Localiza Wallpaper.png em caminhos esperados
    local WALLPAPER_SRC=""
    for candidate in \
        "$SCRIPT_DIR/Wallpaper.png" \
        "$PWD/Wallpaper.png" \
        "$HOME/Dotfiles/Linux/Fedora/Wallpaper.png" \
        "$HOME/Downloads/Dotfiles/Linux/Fedora/Wallpaper.png"
    do
        if [ -f "$candidate" ]; then
            WALLPAPER_SRC="$candidate"
            break
        fi
    done

    if [ -n "$WALLPAPER_SRC" ]; then
        cp "$WALLPAPER_SRC" "$WALLPAPER_DIR/Wallpaper.png"
        cp "$WALLPAPER_SRC" "$BACKGROUNDS_DIR/Wallpaper.png"
        gsettings set org.gnome.desktop.background picture-uri "file://$BACKGROUNDS_DIR/Wallpaper.png"
        gsettings set org.gnome.desktop.background picture-uri-dark "file://$BACKGROUNDS_DIR/Wallpaper.png"
        gsettings set org.gnome.desktop.background picture-options 'zoom'
        echo -e "${GREEN}Wallpaper estatico definido para $BACKGROUNDS_DIR/Wallpaper.png.${NC}"
    else
        echo -e "${YELLOW}[!] Arquivo Wallpaper.png nao encontrado; mantendo wallpaper atual.${NC}"
    fi

    echo "Instalando Hidamari Wallpaper Changer via Flathub..."
    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true
    flatpak install flathub io.github.jeffshee.Hidamari -y --noninteractive
    flatpak override --user io.github.jeffshee.Hidamari \
        --filesystem="$HOME/Videos:ro" \
        --filesystem="$HOME/Pictures:ro" \
        --env=WEBKIT_DISABLE_DMABUF_RENDERER=1

    # Autostart no GNOME após o carregamento da sessão
    cat <<EOF > "$HOME/.config/autostart/io.github.jeffshee.Hidamari.desktop"
[Desktop Entry]
Type=Application
Name=Hidamari
Comment=Web Wallpaper for Linux
Exec=/usr/bin/flatpak run io.github.jeffshee.Hidamari -b
Icon=io.github.jeffshee.Hidamari
Terminal=false
Categories=Utility;
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=5
EOF

    # Localiza index.html em caminhos esperados
    local INDEX_SRC=""
    for candidate in \
        "$SCRIPT_DIR/index.html" \
        "$PWD/index.html" \
        "$HOME/Dotfiles/Linux/Fedora/index.html" \
        "$HOME/Downloads/Dotfiles/Linux/Fedora/index.html"
    do
        if [ -f "$candidate" ]; then
            INDEX_SRC="$candidate"
            break
        fi
    done

    if [ -n "$INDEX_SRC" ]; then
        cp "$INDEX_SRC" "$WEB_WALLPAPER_FILE"
        cat <<EOF > "$CONFIG_DIR/config.json"
{
   "version": 4,
   "mode": "MODE_WEBPAGE",
   "data_source": {
      "Default": "file://$WEB_WALLPAPER_FILE"
   },
   "is_mute": true,
   "audio_volume": 50,
   "is_static_wallpaper": false,
   "static_wallpaper_blur_radius": 5,
   "is_pause_when_maximized": true,
   "is_mute_when_maximized": false,
   "fade_duration_sec": 1.5,
   "fade_interval": 0.1,
   "is_show_systray": false,
   "is_first_time": false
}
EOF
        echo -e "${GREEN}Hidamari configurado em MODE_WEBPAGE com $WEB_WALLPAPER_FILE!${NC}"
    else
        echo -e "${YELLOW}[!] Arquivo index.html nao encontrado; Hidamari e autostart configurados sem alterar o modo atual.${NC}"
    fi
}

configurar_conky() {
    echo -e "${YELLOW}>>> Configurando Conky (Tema Gotham)...${NC}"

    # 1. Instala Conky nativo do Fedora (não precisa de PPA nem conky-manager2)
    sudo dnf install -y conky

    local CONKY_DIR="$HOME/.conky"
    local THEME_DIR="$CONKY_DIR/Gotham"
    mkdir -p "$THEME_DIR" "$HOME/.config/autostart"

    # 2. Cria o arquivo de configuração do tema Gotham (cor preta em 9E9E9E)
    cat <<'EOF' > "$THEME_DIR/Gotham"
conky.config = {
    use_xft = true,
    font = 'DejaVu Sans:size=9',
    update_interval = 1,
    total_run_times = 0,
    own_window = true,
    own_window_type = 'normal',
    own_window_hints = 'undecorated,below,sticky,skip_taskbar,skip_pager',
    own_window_colour = '#00000000',
    double_buffer = true,
    draw_shades = false,
    draw_outline = false,
    draw_borders = false,
    draw_graph_borders = false,
    default_color = 'EAEAEA',
    alignment = 'top_left',
    gap_x = 80,
    gap_y = 60,
    no_buffers = true,
    uppercase = false,
    cpu_avg_samples = 2,
    net_avg_samples = 1,
    override_utf8_locale = true,
    use_spacer = 'none',
    minimum_width = 460,
    minimum_height = 170,
};

conky.text = [[
${color EAEAEA}${font DejaVu Sans:bold:size=54}${time %I:%M}${font}${color 9E9E9E}${font DejaVu Sans:size=22}  ${time %d} ${color EAEAEA}${font DejaVu Sans:size=13}${execi 60 LC_TIME=en_US.UTF-8 date +%B} ${time %Y}${font}
${color 9E9E9E}${font DejaVu Sans:size=20}${execi 60 LC_TIME=en_US.UTF-8 date +%A}${font}
${voffset 6}${font DejaVu Sans:size=10}${color 9E9E9E}HD ${color EAEAEA}${fs_free /}/${fs_size /}   ${color 9E9E9E}RAM ${color EAEAEA}$mem/$memmax   ${color 9E9E9E}CPU ${color EAEAEA}${cpu cpu0}%${font}
]];
EOF

    # 3. Script de inicialização compatível com Fedora (GNOME Wayland/Xorg)
    cat <<'EOF' > "$CONKY_DIR/conky-startup.sh"
#!/bin/sh
sleep 8
pkill -9 -x conky 2>/dev/null || true
cd "$HOME/.conky/Gotham" || exit 1
conky -c "$HOME/.conky/Gotham/Gotham" -d
EOF
    chmod +x "$CONKY_DIR/conky-startup.sh"

    # 4. Autostart automático no login do GNOME (sem depender do Conky Manager)
    cat <<EOF > "$HOME/.config/autostart/conky-gotham.desktop"
[Desktop Entry]
Type=Application
Name=Conky Gotham
Comment=Widget de sistema na área de trabalho
Exec=$CONKY_DIR/conky-startup.sh
Terminal=false
Categories=System;Monitor;
X-GNOME-Autostart-enabled=true
EOF

    # 5. Inicia o Conky em segundo plano agora
    "$CONKY_DIR/conky-startup.sh" &

    echo ""
    echo -e "${GREEN}========================================================${NC}"
    echo -e "${GREEN}   CONKY (TEMA GOTHAM) CONFIGURADO E ATIVO!${NC}"
    echo -e "${GREEN}========================================================${NC}"
    echo "O widget já foi iniciado e configurado para abrir no login."
    echo "Nota: Se no Wayland aparecer fundo sólido ou borda na janela,"
    echo "altere 'own_window_type' em ~/.conky/Gotham/Gotham para 'override'."
    echo "========================================================"
}

configurar_extensoes_gnome() {
    echo -e "${YELLOW}>>> Instalando Extensoes ArcMenu e Blur My Shell...${NC}"
    sudo dnf install -y git pipx glib2

    garantir_gext

    gext install arcmenu@arcmenu.com || true
    gext install blur-my-shell@aunetx || true

    glib-compile-schemas "$HOME/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com/schemas/" 2>/dev/null || true
    glib-compile-schemas "$HOME/.local/share/gnome-shell/extensions/blur-my-shell@aunetx/schemas/" 2>/dev/null || true

    gnome-extensions enable arcmenu@arcmenu.com 2>/dev/null || true
    gnome-extensions enable blur-my-shell@aunetx 2>/dev/null || true

    # Blur My Shell Dconf
    dconf load /org/gnome/shell/extensions/blur-my-shell/ <<EOF
[/]
pipelines={'pipeline_default': {'name': <'Default'>, 'effects': <[<{'type': <'native_static_gaussian_blur'>, 'id': <'effect_000000000000'>, 'params': <{'radius': <30>, 'brightness': <0.59999999999999998>}>}>]>}, 'pipeline_default_rounded': {'name': <'Default rounded'>, 'effects': <[<{'type': <'native_static_gaussian_blur'>, 'id': <'effect_000000000001'>, 'params': <{'radius': <30>, 'brightness': <0.59999999999999998>}>}>, <{'type': <'corner'>, 'id': <'effect_000000000002'>, 'params': <{'radius': <24>}>}>]>}}
settings-version=2

[appfolder]
blur=false
brightness=0.59999999999999998
sigma=30

[applications]
blur=true
blur-on-overview=false
brightness=1.0
dynamic-opacity=false
enable-all=false
opacity=180
sigma=20
whitelist=['org.gnome.Nautilus', 'Gnome-terminal']

[coverflow-alt-tab]
pipeline='pipeline_default'

[dash-to-dock]
blur=false
brightness=0.59999999999999998
override-background=false
pipeline='pipeline_default_rounded'
sigma=0
static-blur=false
style-dash-to-dock=0

[dash-to-panel]
blur-original-panel=false

[hidetopbar]
compatibility=false

[lockscreen]
pipeline='pipeline_default'

[overview]
blur=true
pipeline='pipeline_default'
style-components=2

[panel]
blur=false
brightness=0.59999999999999998
force-light-text=false
override-background=true
override-background-dynamically=false
pipeline='pipeline_default'
sigma=0
static-blur=false
style-panel=0
unblur-in-overview=true

[screenshot]
pipeline='pipeline_default'

[window-list]
brightness=0.59999999999999998
sigma=30
EOF

    # ArcMenu Dconf (ajustado para o ícone do Fedora)
    dconf load /org/gnome/shell/extensions/arcmenu/ <<EOF
[/]
dash-to-panel-standalone=false
force-menu-location='Off'
group-apps-alphabetically-list-layouts=true
hide-overview-on-arcmenu-open=false
hide-overview-on-startup=false
menu-background-color='rgba(32,32,34,0.496667)'
menu-border-color='rgba(60,60,60,0.596667)'
menu-button-appearance='Icon'
menu-button-icon='resource:///org/gnome/shell/extensions/arcmenu/icons/scalable/actions/distro-fedora-symbolic.svg'
menu-button-icon-size=22
menu-layout='11'
multi-lined-labels=true
override-menu-theme=true
prefs-visible-page=0
quicklinks-item-icon-size='Default'
recently-installed-apps=['winetricks.desktop', 'com.protonvpn.www.desktop']
runner-show-settings-button=true
scrollbars-visible=true
scrollview-fade-effect=true
search-entry-border-radius=(true, 25)
show-activities-button=true
show-tooltips=true
update-notifier-project-version=70
EOF

    echo -e "${GREEN}Configurações de Extensões importadas com sucesso!${NC}"
}

configurar_arcmenu_w11_fedora() {
    echo -e "${YELLOW}>>> Configurando ArcMenu estilo Windows 11 (Fedora)...${NC}"

    dconf write /org/gnome/shell/extensions/arcmenu/menu-layout "'11'"
    dconf write /org/gnome/shell/extensions/arcmenu/menu-button-appearance "'Icon'"
    dconf write /org/gnome/shell/extensions/arcmenu/menu-button-icon "'resource:///org/gnome/shell/extensions/arcmenu/icons/scalable/actions/distro-fedora-symbolic.svg'"
    dconf write /org/gnome/shell/extensions/arcmenu/menu-button-icon-size 22
    dconf write /org/gnome/shell/extensions/arcmenu/override-menu-theme true
    dconf write /org/gnome/shell/extensions/arcmenu/menu-background-color "'rgba(32,32,34,0.72)'"
    dconf write /org/gnome/shell/extensions/arcmenu/menu-border-color "'rgba(255,255,255,0.08)'"
    dconf write /org/gnome/shell/extensions/arcmenu/menu-border-radius 12
    dconf write /org/gnome/shell/extensions/arcmenu/menu-height 680
    dconf write /org/gnome/shell/extensions/arcmenu/search-entry-border-radius "(true, 8)"
    dconf write /org/gnome/shell/extensions/arcmenu/force-menu-location "'BottomCentered'"

    local ARCMENU_DIR
    ARCMENU_DIR=$(find "$HOME/.local/share/gnome-shell/extensions/arcmenu@arcmenu.com" \
                       "/usr/share/gnome-shell/extensions/arcmenu@arcmenu.com" \
                       -maxdepth 0 2>/dev/null | head -n 1)

    if [ -n "$ARCMENU_DIR" ] && [ -f "$ARCMENU_DIR/menuButton.js" ]; then
        local SUDO=""
        [ -w "$ARCMENU_DIR/menuButton.js" ] || SUDO="sudo"

        [ -e "$ARCMENU_DIR/menuButton.js.bak" ] || $SUDO cp "$ARCMENU_DIR/menuButton.js" "$ARCMENU_DIR/menuButton.js.bak"

        $SUDO python3 - "$ARCMENU_DIR/menuButton.js" <<'PYEOF'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
txt = path.read_text(encoding="utf-8")

pattern = re.compile(
    r"(case Constants\.MenuLocation\.BOTTOM_CENTERED:\s*x = xCentered;\s*y = yBottom)(?:\s*-\s*\d+)?(;\s*break;)"
)
new_txt, count = pattern.subn(r"\1 - 56\2", txt, count=1)
if count > 0:
    path.write_text(new_txt, encoding="utf-8")
PYEOF
        echo -e "${GREEN}ArcMenu Windows 11 aplicado no Fedora (-56px acima da barra).${NC}"
    else
        echo -e "${YELLOW}[!] Diretório do ArcMenu não encontrado no Fedora; dconf salvo.${NC}"
    fi
}

# ==============================================================================
# 2. CATALOGO DE APPS E FUNCAO DE INSTALACAO (FEDORA)
# ==============================================================================

APPS_DNF=(
    "git"
    "curl"
    "wget"
    "pipx"
    "gcc"
    "gcc-c++"
    "make"
    "gamemode"      # GameMode
    "gnome-tweaks"  # GNOME Tweaks
    "golang"        # Linguagem Go
    "php-cli"       # Linguagem PHP (Terminal/CLI)
)

FLATPAK_PERSONAL_SECURITY=(
    "com.bitwarden.desktop"             # Gerenciador de Senhas Bitwarden
    "com.protonvpn.www"                 # VPN Proton
    "io.ente.auth"                      # Autenticação 2FA
    "com.github.tchx84.Flatseal"        # Flatseal (Gerenciador de Permissoes Flatpak)
)

FLATPAK_UTILS=(
    "com.mattjakeman.ExtensionManager"  # Gnome Extensions Manager
    "org.openrgb.OpenRGB"               # OpenRGB
    "io.github.jeffshee.Hidamari"       # Wallpaper Animado
)

FLATPAK_DEV=(
    "com.visualstudio.code"             # VSCode
    "com.google.AndroidStudio"          # Android Studio
    "cc.arduino.IDE2"                   # Arduino IDE 2
    "org.onlyoffice.desktopeditors"     # OnlyOffice
)

FLATPAK_LAZER=(
    "com.spotify.Client"                # Spotify
    "com.discordapp.Discord"            # Discord
    "com.valvesoftware.Steam"           # Steam
    "net.lutris.Lutris"                 # Lutris
    "com.heroicgameslauncher.hgl"       # Heroic Games Launcher
    "ru.linux_gaming.PortProton"        # Proton GE
)

instalar_apps_dnf() {
    echo -e "${CYAN}>>> Instalando pacotes nativos via DNF...${NC}"
    if [ "${#APPS_DNF[@]}" -gt 0 ]; then
        sudo dnf install -y "${APPS_DNF[@]}"
        echo -e "${GREEN}Pacotes DNF instalados com sucesso!${NC}"
    fi
}

instalar_categoria_flatpak() {
    local NOME_CAT="$1"
    shift
    local APPS=("$@")
    echo -e "${CYAN}>>> Instalando categoria: [ $NOME_CAT ]...${NC}"

    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true

    for app in "${APPS[@]}"; do
        if flatpak info "$app" &>/dev/null; then
            echo -e "${GREEN}[OK] $app já está instalado.${NC}"
        else
            echo "Instalando $app..."
            flatpak install -y --noninteractive flathub "$app"
        fi
    done
}

garantir_gext() {
    if ! command -v pipx &>/dev/null; then
        sudo dnf install -y pipx
    fi

    export PATH="$HOME/.local/bin:$PATH"

    if command -v pipx &>/dev/null; then
        pipx ensurepath >/dev/null 2>&1 || true
    fi

    if ! command -v gext &>/dev/null; then
        pipx install gnome-extensions-cli --system-site-packages
    fi
}

# ==============================================================================
# 3. MENU PRINCIPAL - ESCOLHA DE MODOS (MINIMO, COMPLETO, PERSONALIZADO)
# ==============================================================================

verificar_timeshift

# Prepara pacotes DNF base e Flatpak/Flathub para todos os modos
instalar_apps_dnf
if ! command -v flatpak &> /dev/null; then
    sudo dnf install -y flatpak
fi
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

echo ""
echo -e "${CYAN}========================================================${NC}"
echo -e "${CYAN}         ESCOLHA O MODO DE INSTALACAO DO SETUP          ${NC}"
echo -e "${CYAN}========================================================${NC}"
echo -e "${YELLOW}[1] MODO MINIMO       ${NC} -> Apenas Seguranca, DNS/Firewall e Utilitarios."
echo -e "${YELLOW}[2] MODO COMPLETO     ${NC} -> Instala TUDO (Apps de Lazer/Dev + Todas Customizacoes)."
echo -e "${YELLOW}[3] MODO PERSONALIZADO${NC} -> Abre janela grafica (Zenity) para escolher itens um por um."
echo -e "${CYAN}========================================================${NC}"

read -r -p ">>> Digite o modo desejado [1, 2 ou 3]: " MODO_ESCOLHIDO

case "$MODO_ESCOLHIDO" in
    1)
        echo -e "${GREEN}>>> Executando MODO MINIMO...${NC}"
        limpar_bloatware
        configurar_seguranca_dns
        configurar_navegador_brave
        configurar_atualizacoes_repos
        instalar_categoria_flatpak "SEGURANCA & PRIVACIDADE" "${FLATPAK_PERSONAL_SECURITY[@]}"
        ;;
    2)
        echo -e "${GREEN}>>> Executando MODO COMPLETO (Sua Fortaleza Digital)...${NC}"
        limpar_bloatware
        configurar_seguranca_dns
        configurar_navegador_brave
        configurar_atualizacoes_repos
        configurar_hardware_grub
        configurar_webapps
        configurar_stack_dev_cybersec
        configurar_visual_gnome
        configurar_wallpapers_hidamari
        configurar_conky
        configurar_extensoes_gnome
        configurar_arcmenu_w11_fedora

        instalar_categoria_flatpak "SEGURANCA & PRIVACIDADE" "${FLATPAK_PERSONAL_SECURITY[@]}"
        instalar_categoria_flatpak "UTILITARIOS DO SISTEMA" "${FLATPAK_UTILS[@]}"
        instalar_categoria_flatpak "DESENVOLVIMENTO & PRODUTIVIDADE" "${FLATPAK_DEV[@]}"
        instalar_categoria_flatpak "LAZER & JOGOS" "${FLATPAK_LAZER[@]}"
        ;;
    3)
        echo -e "${GREEN}>>> Executando MODO PERSONALIZADO...${NC}"
        if ! command -v zenity &> /dev/null; then
            sudo dnf install -y zenity
        fi

        # --- SELECAO DE APLICATIVOS (Zenity) ---
        TODOS_APPS=("${FLATPAK_PERSONAL_SECURITY[@]}" "${FLATPAK_UTILS[@]}" "${FLATPAK_DEV[@]}" "${FLATPAK_LAZER[@]}")
        ZENITY_LIST_APPS=()
        for app in "${TODOS_APPS[@]}"; do
            ZENITY_LIST_APPS+=(FALSE "$app")
        done

        APPS_SELECIONADOS=$(zenity --list \
            --title="Modo Personalizado - Selecao de Apps" \
            --text="Marque quais aplicativos deseja instalar:" \
            --checklist --column="Instalar?" --column="ID do Aplicativo (Flathub)" \
            --width=520 --height=450 --separator=" " "${ZENITY_LIST_APPS[@]}")

        if [ -n "$APPS_SELECIONADOS" ]; then
            read -ra APPS_PARA_INSTALAR <<< "$APPS_SELECIONADOS"
            instalar_categoria_flatpak "CUSTOMIZADO" "${APPS_PARA_INSTALAR[@]}"
        fi

        # --- SELECAO DE CONFIGURACOES DO SISTEMA (Zenity) ---
        OPCOES_SISTEMA=(
            TRUE "1. Limpar Bloatware (Remover LibreOffice, Brasero, Clima, etc)"
            TRUE "2. Seguranca e Privacidade (firewalld, DNS Cloudflare, Limpeza Auto)"
            TRUE "2.1 CONFIGURANDO O BRAVE"
            TRUE "3. Repositorios RPM Fusion, DNF Rapido e Updates Automaticos"
            TRUE "4. Drivers de Hardware (CPU/GPU) e Tema GRUB Vimix"
            TRUE "5. WebApps Isolados (TryHackMe, HackTheBox, Notion, HackingClub)"
            TRUE "6. Visual GNOME Base (Tema Escuro, Efeitos 3D, Barra Inferior Dash to Panel)"
            TRUE "7. Wallpapers Estaticos e Animacao Hidamari"
            TRUE "8. Monitoramento Conky (Widget Gotham no Desktop)"
            TRUE "9. Extensoes Gnome (ArcMenu Eleven + Blur My Shell)"
            TRUE "9.1 CONFIGURANDO ARCMENU ESTILO WINDOWS 11 (FEDORA)"
            TRUE "10. Stack Dev & CyberSec (Podman/Docker, Nmap, Wireshark, SQLMap, NVM, SDKMAN)"
        )

        AJUSTES_SELECIONADOS=$(zenity --list \
            --title="Modo Personalizado - Customizacoes do Sistema" \
            --text="Marque as configuracoes e otimizacoes que deseja aplicar:" \
            --checklist --column="Aplicar?" --column="Configuracao / Modulo" \
            --width=680 --height=450 --separator="|" "${OPCOES_SISTEMA[@]}")

        if [ -n "$AJUSTES_SELECIONADOS" ]; then
            if [[ "$AJUSTES_SELECIONADOS" == *"1. Limpar"* ]]; then limpar_bloatware; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"2. Seguranca"* ]]; then configurar_seguranca_dns; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"2.1 CONFIGURANDO O BRAVE"* ]]; then configurar_navegador_brave; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"3. Repositorios"* ]]; then configurar_atualizacoes_repos; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"4. Drivers"* ]]; then configurar_hardware_grub; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"5. WebApps"* ]]; then configurar_webapps; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"6. Visual"* ]]; then configurar_visual_gnome; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"7. Wallpapers"* ]]; then configurar_wallpapers_hidamari; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"8. Monitoramento"* ]]; then configurar_conky; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"9. Extensoes"* ]]; then configurar_extensoes_gnome; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"9.1 CONFIGURANDO ARCMENU"* ]]; then configurar_arcmenu_w11_fedora; fi
            if [[ "$AJUSTES_SELECIONADOS" == *"10. Stack Dev"* ]]; then configurar_stack_dev_cybersec; fi
        fi
        ;;
    *)
        echo -e "${RED}Opcao invalida! Instalando apenas o Minimo de Seguranca...${NC}"
        configurar_seguranca_dns
        instalar_categoria_flatpak "UTILITARIOS" "${FLATPAK_UTILS[@]}"
        ;;
esac

# ==============================================================================
# 4. REGRAS OPENRGB E FINALIZACAO
# ==============================================================================
echo -e "${YELLOW}>>> Configurando permissoes de hardware para o OpenRGB...${NC}"
if ! sudo dnf install -y openrgb-udev-rules 2>/dev/null; then
    if curl -fsSL "https://openrgb.org/releases/release_0.9/60-openrgb.rules" -o /tmp/60-openrgb.rules && [ -s /tmp/60-openrgb.rules ]; then
        sudo mv /tmp/60-openrgb.rules /etc/udev/rules.d/60-openrgb.rules
        sudo chmod 644 /etc/udev/rules.d/60-openrgb.rules
    else
        echo -e "${YELLOW}[!] Nao foi possivel baixar as regras udev do OpenRGB agora.${NC}"
    fi
fi

# Habilita acesso I2C para controle de RGB em placa-mae/RAM (PC fisico)
if getent group i2c >/dev/null 2>&1; then
    sudo usermod -aG i2c "$USER" 2>/dev/null || true
fi
echo "i2c-dev" | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
sudo udevadm control --reload-rules && sudo udevadm trigger

# Previne crash de Qt6/fontconfig e garante acesso USB/I2C no Flatpak do OpenRGB
rm -rf "$HOME/.cache/fontconfig" "$HOME/.var/app/org.openrgb.OpenRGB/cache/fontconfig"
fc-cache -f 2>/dev/null || true
if flatpak info org.openrgb.OpenRGB &>/dev/null; then
    flatpak override --user org.openrgb.OpenRGB \
        --device=all \
        --nosocket=wayland \
        --env=QT_QPA_PLATFORM=xcb
fi

# ==============================================================================
# LIMPEZA SEGURA POS-SETUP
# ==============================================================================
echo -e "${YELLOW}>>> Limpando cache DNF e runtimes Flatpak nao utilizados...${NC}"
sudo dnf clean all
flatpak uninstall --unused -y

echo ""
echo -e "${GREEN}>>> SETUP FEDORA CONCLUIDO COM SUCESSO!${NC}"
echo -e "${YELLOW}>>> LEMBRETES:${NC}"
echo "- HIDAMARI e CONKY: Já foram configurados no autostart (~/.config/autostart)."
echo "- OPENRGB: Para iniciar minimizado no login, adicione: flatpak run org.openrgb.OpenRGB --startminimized"
echo -e "${RED}IMPORTANTE: Como o Fedora usa Wayland por padrao, faca LOGOFF e LOGIN (ou reinicie) para ativar todas as extensoes, grupos e temas.${NC}"