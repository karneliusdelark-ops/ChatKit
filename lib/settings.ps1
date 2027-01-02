param(
    [switch]$NoDpi
)

# settings.ps1 (ChatKit) — окно настройки кита: чат, озвучка, игра, управление сервисами.
# Все значения — в settings.json рядом со скриптом. Сохранение перезапускает сервисы,
# чтобы новые настройки применились сразу.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$settingsFile = Join-Path $root 'settings.json'
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$uiLog = Join-Path $logDir 'settings.log'
function Write-UiLog($m) { try { Add-Content -Path $uiLog -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

$scripts = @('chat-overlay.ps1', 'chat-tts.ps1', 'game-borderless.ps1', 'game-window-fix.ps1')
$scriptNames = @{
    'chat-overlay.ps1' = 'Чат поверх игры'
    'chat-tts.ps1' = 'Озвучка'
    'game-borderless.ps1' = 'Игра без рамки'
    'game-window-fix.ps1' = 'Подготовка окна игры'
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing, System.Security
if (-not $NoDpi) {
    try { Add-Type @'
using System.Runtime.InteropServices;
public static class ChatKitDpi { [DllImport("user32.dll")] public static extern void SetProcessDPIAware(); }
'@; [ChatKitDpi]::SetProcessDPIAware() } catch {}
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ChatKit — настройки" Width="760" Height="660" MinWidth="680" MinHeight="580"
        WindowStartupLocation="CenterScreen" Background="#141821" Foreground="#E8EDF4"
        FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="TextBlock">
      <Setter Property="Foreground" Value="#E8EDF4"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style TargetType="Label">
      <Setter Property="Foreground" Value="#A9B4C4"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#1E2430"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#2E3747"/>
      <Setter Property="SelectionBrush" Value="#3B7DED"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="Margin" Value="0,4"/>
      <Setter Property="CaretBrush" Value="#FFFFFF"/>
    </Style>
    <Style TargetType="PasswordBox">
      <Setter Property="Background" Value="#1E2430"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#2E3747"/>
      <Setter Property="Padding" Value="6,4"/>
      <Setter Property="Margin" Value="0,4"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E8EDF4"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Margin" Value="0,6"/>
    </Style>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2A3444"/>
      <Setter Property="Foreground" Value="#E8EDF4"/>
      <Setter Property="BorderBrush" Value="#3A465A"/>
      <Setter Property="Padding" Value="12,6"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="Accent" TargetType="Button">
      <Setter Property="Background" Value="#3B7DED"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#3B7DED"/>
      <Setter Property="Padding" Value="16,7"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="Hint" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#7F8B9C"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Tab" TargetType="TabItem">
      <Setter Property="Foreground" Value="#A9B4C4"/>
      <Setter Property="Background" Value="#1A1F29"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="#2E3747"
                    BorderThickness="1,1,1,0" CornerRadius="8,8,0,0" Margin="0,0,4,0" Padding="{TemplateBinding Padding}">
              <ContentPresenter ContentSource="Header" HorizontalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="b" Property="Background" Value="#3B7DED"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#2A3444"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Combo" TargetType="ComboBox">
      <Setter Property="Background" Value="#1E2430"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      
      <Setter Property="Margin" Value="0,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton x:Name="toggle" Focusable="False" ClickMode="Press" Background="#1E2430"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border Background="{TemplateBinding Background}" BorderBrush="#2E3747" BorderThickness="1" CornerRadius="6">
                      <Grid>
                        <Grid.ColumnDefinitions>
                          <ColumnDefinition Width="*"/>
                          <ColumnDefinition Width="26"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock Grid.Column="1" Text="▾" Foreground="#A9B4C4" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Grid>
                    </Border>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <Border Background="Transparent" Padding="10,0,30,0" HorizontalAlignment="Stretch" VerticalAlignment="Stretch" IsHitTestVisible="False">
                <ContentPresenter VerticalAlignment="Center" IsHitTestVisible="False"
                                  TextElement.Foreground="{TemplateBinding Foreground}"
                                  Content="{TemplateBinding SelectionBoxItem}"
                                  ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              </Border>
              <Popup x:Name="PART_Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
                <Border Background="#1E2430" BorderBrush="#3A465A" BorderThickness="1" CornerRadius="6" MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
                  <ScrollViewer MaxHeight="240">
                    <StackPanel IsItemsHost="True" Margin="2"/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Setter Property="ItemContainerStyle">
        <Setter.Value>
          <Style TargetType="ComboBoxItem">
            <Setter Property="Foreground" Value="#E8EDF4"/>
            <Setter Property="Padding" Value="8,6"/>
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="ComboBoxItem">
                  <Border x:Name="ib" Background="Transparent" CornerRadius="4" Padding="{TemplateBinding Padding}">
                    <ContentPresenter/>
                  </Border>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsHighlighted" Value="True">
                      <Setter TargetName="ib" Property="Background" Value="#2A3444"/>
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

    <StackPanel Grid.Row="0" Margin="0,0,0,10">
      <TextBlock Text="ChatKit" FontSize="22" FontWeight="SemiBold"/>
      <TextBlock Style="{StaticResource Hint}" Text="Чат VK поверх игры, озвучка и окно игры без рамки"/>
    </StackPanel>

    <TabControl Grid.Row="1" x:Name="tabs" Background="Transparent" BorderBrush="#2E3747" Padding="0">
      <TabItem Header="Чат" Style="{StaticResource Tab}">
        <Grid Margin="10,14,10,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="170"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <Label Grid.Row="0" Grid.Column="0" Content="Канал VK"/>
          <TextBox Grid.Row="0" Grid.Column="1" x:Name="channel"/>

          <Label Grid.Row="1" Grid.Column="0" Content="Ссылка на чат"/>
          <TextBox Grid.Row="1" Grid.Column="1" x:Name="widgetUrl"
                   ToolTip="Ссылка на виджет общего чата (multichat), например http://stream.georoot.su/w/&lt;токен&gt;. Если заполнена, сообщения берутся из него (/data), VK-канал не обязателен."/>

          <CheckBox Grid.Row="2" Grid.Column="0" Grid.ColumnSpan="2" x:Name="windowMode"
                    Content="Показывать только сообщения за последние минуты (в тишине панель скрыта)"/>

          <Label Grid.Row="3" Grid.Column="0" Content="Окно показа, сек"/>
          <TextBox Grid.Row="3" Grid.Column="1" x:Name="windowSec"/>

          <Label Grid.Row="4" Grid.Column="0" Content="Размер панели, px"/>
          <Grid Grid.Row="4" Grid.Column="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="28"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <TextBox Grid.Column="0" x:Name="overlayW"/>
            <TextBlock Grid.Column="1" Text="×" HorizontalAlignment="Center"/>
            <TextBox Grid.Column="2" x:Name="overlayH"/>
          </Grid>

          <Label Grid.Row="5" Grid.Column="0" Content="Привязка панели"/>
          <ComboBox Grid.Row="5" Grid.Column="1" x:Name="anchor" Style="{StaticResource Combo}"/>

          <Label Grid.Row="6" Grid.Column="0" Content="Отступ от угла, px"/>
          <Grid Grid.Row="6" Grid.Column="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="28"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <TextBox Grid.Column="0" x:Name="marginX"/>
            <TextBlock Grid.Column="1" Text="×" HorizontalAlignment="Center"/>
            <TextBox Grid.Column="2" x:Name="marginY"/>
          </Grid>

          <TextBlock Grid.Row="7" Grid.Column="1" Style="{StaticResource Hint}" VerticalAlignment="Top" Margin="0,8,0,0"
                     Text="«К окну игры» — панель садится в правый нижний угол окна активной игры (любой, не только Enshrouded; если игры нет — угол экрана). «К экрану» — всегда угол экрана, независимо от игры. «Ссылка на чат» — если заполнена, сообщения берутся из виджета общего чата (multichat), иначе из VK-канала."/>

          <CheckBox Grid.Row="8" Grid.ColumnSpan="2" x:Name="clockOn"
                    Content="Часы под панелью чата (по времени компьютера)"/>

          <Button Grid.Row="9" Grid.Column="1" x:Name="btnOverlayTest" Content="Показать тестовое окно"
                  HorizontalAlignment="Left"/>
        </Grid>
      </TabItem>

      <TabItem Header="Озвучка" Style="{StaticResource Tab}">
        <ScrollViewer VerticalScrollBarVisibility="Auto">
          <Grid Margin="10,14,10,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="170"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
</Grid.RowDefinitions>

            <CheckBox Grid.Row="0" Grid.ColumnSpan="2" x:Name="ttsOff"
                      Content="Озвучка выключена (кроме теста голоса)"/>

            <CheckBox Grid.Row="1" Grid.ColumnSpan="2" x:Name="preload"
                      Content="Предзагружать голоса на сервере перед озвучкой"/>

            <Label Grid.Row="2" Grid.Column="0" Content="Адрес TTS"/>
            <TextBox Grid.Row="2" Grid.Column="1" x:Name="ttsUrl"/>

            <Label Grid.Row="3" Grid.Column="0" Content="Токен"/>
            <PasswordBox Grid.Row="3" Grid.Column="1" x:Name="ttsToken"
                         ToolTip="Токен TTS. Хранится в settings.json зашифрованным (Windows DPAPI)."/> 

            <Label Grid.Row="4" Grid.Column="0" Content="Женские голоса"/>
            <TextBox Grid.Row="4" Grid.Column="1" x:Name="femaleVoices"/>

            <Label Grid.Row="5" Grid.Column="0" Content="Мужские голоса"/>
            <TextBox Grid.Row="5" Grid.Column="1" x:Name="maleVoices"/>

            <Label Grid.Row="6" Grid.Column="0" Content="Паузы, мс"/>
            <Grid Grid.Row="6" Grid.Column="1">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="28"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <TextBox Grid.Column="0" x:Name="pauseSpeaker"/>
              <TextBlock Grid.Column="1" Text="/" HorizontalAlignment="Center"/>
              <TextBox Grid.Column="2" x:Name="pauseSame"/>
            </Grid>

            <Label Grid.Row="7" Grid.Column="0" Content="Отставание, сек"/>
            <TextBox Grid.Row="7" Grid.Column="1" x:Name="ttsLag" ToolTip="0 — читать все сообщения без ограничения по возрасту"/>

            <Label Grid.Row="8" Grid.Column="0" Content="Громкость озвучки"/>
            <Grid Grid.Row="8" Grid.Column="1">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="52"/>
              </Grid.ColumnDefinitions>
              <Slider Grid.Column="0" x:Name="ttsVolume" Minimum="0" Maximum="100" TickFrequency="5" IsSnapToTickEnabled="True" ToolTip="0–100%. Меняется сразу, перезапуск не нужен"
                      VerticalAlignment="Center" Margin="0,4"/>
              <TextBlock Grid.Column="1" x:Name="ttsVolumeLabel" Text="100%" HorizontalAlignment="Right" VerticalAlignment="Center"/>
            </Grid>

            <TextBlock Grid.Row="9" Grid.Column="0" Grid.ColumnSpan="2" Style="{StaticResource Hint}" VerticalAlignment="Top" Margin="0,4,0,0"
                       Text="Голоса — через запятую. Паузы: между разными людьми / при одном человеке. Голос закрепляется за ником автоматически."/>

            <StackPanel Grid.Row="10" Grid.Column="0" Grid.ColumnSpan="2" Orientation="Horizontal" Margin="0,8,0,0">
              <Button x:Name="btnTtsTest" Content="Проверить голос"/>
              <Button x:Name="btnVoices" Content="Голоса на сервере"/>
            </StackPanel>
          </Grid>
        </ScrollViewer>
      </TabItem>
      <TabItem Header="Модели" Style="{StaticResource Tab}">
        <Grid Margin="10,14,10,10">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <TextBlock Grid.Row="0" x:Name="modelsSummary" TextWrapping="Wrap" Text="Сервер не проверен" Margin="0,0,0,8"/>

          <ListView Grid.Row="1" x:Name="modelsList" Background="#1E2430" BorderBrush="#2E3747" BorderThickness="1" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                    Foreground="#E8EDF4" SelectionMode="Single">
            <ListView.View>
              <GridView AllowsColumnReorder="False">
                <GridViewColumn Header="Голос" Width="96" DisplayMemberBinding="{Binding Voice}"/>
                <GridViewColumn Header="Тембр" Width="200" DisplayMemberBinding="{Binding Timbre}"/>
                <GridViewColumn Header="Модель" Width="120" DisplayMemberBinding="{Binding Model}"/>
                <GridViewColumn Header="Для чата" Width="76" DisplayMemberBinding="{Binding Chat}"/>
                <GridViewColumn Header="Статус" Width="230" DisplayMemberBinding="{Binding Status}"/>
              </GridView>
            </ListView.View>
          </ListView>

          <WrapPanel Grid.Row="2" Margin="0,10,0,0">
            <Button x:Name="btnCheckAll" Content="Проверить все"/>
            <Button x:Name="btnUseInChat" Content="Включить в чате"/>
            <Button x:Name="btnMute" Content="Выключить в чате"/>
          </WrapPanel>

          <TextBlock Grid.Row="3" x:Name="modelsHint" Style="{StaticResource Hint}" Margin="0,6,0,0"
                     Text="Двойной клик по голосу — сразу прослушать фразу этим голосом. «Включить/Выключить в чате» — можно ли этим голосом читать сообщения чата. Выключенные голоса не выдаются авторам; уже закреплённые голоса сохраняются как есть."/>
        </Grid>
      </TabItem>

      <TabItem Header="Игра" Style="{StaticResource Tab}">
        <Grid Margin="10,14,10,10">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="170"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <Label Grid.Row="0" Grid.Column="0" Content="Процесс игры"/>
          <Grid Grid.Row="0" Grid.Column="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <ComboBox Grid.Column="0" x:Name="gameProcess" Style="{StaticResource Combo}" IsTextSearchEnabled="True"
                      ToolTip="Выберите запущенную игру из списка. Список обновляется при открытии и кнопкой «Обновить»."/>
            <Button Grid.Column="1" x:Name="btnRefreshGameList" Content="Обновить" Margin="6,0,0,0"
                    ToolTip="Обновить список запущенных игр"/>
          </Grid>

          <Label Grid.Row="1" Grid.Column="0" Content="Стримеры"/>
          <TextBox Grid.Row="1" Grid.Column="1" x:Name="opNick" ToolTip="Ники через запятую: FAFNIR-94, Kriss"/>

          <Label Grid.Row="2" Grid.Column="0" Content="Администраторы"/>
          <TextBox Grid.Row="2" Grid.Column="1" x:Name="adminNicks" ToolTip="Ники через запятую. Помечаются в чате как «Администратор»"/>

          <Label Grid.Row="3" Grid.Column="0" Content="Найдена игра"/>
          <TextBox Grid.Row="3" Grid.Column="1" x:Name="gamePath" IsReadOnly="True"/>

          <TextBlock Grid.Row="4" Grid.Column="0" Grid.ColumnSpan="2" Style="{StaticResource Hint}" VerticalAlignment="Top" Margin="0,8,0,0"
                     Text="Стримеры и администраторы — ники через запятую. Стримеры помечаются как «стример», администраторы — как «Администратор». «Подготовить игру» прописывает Enshrouded оконный режим и отключает оптимизации полного экрана — оверлей станет виден поверх игры. Игра должна быть закрыта."/>

          <StackPanel Grid.Row="5" Grid.Column="1" Orientation="Horizontal" Margin="0,10,0,0">
            <Button x:Name="btnPrepare" HorizontalAlignment="Left" VerticalAlignment="Top" Content="Подготовить игру"/>
            <Button x:Name="btnBorderless" HorizontalAlignment="Left" VerticalAlignment="Top" Content="Безрамочно сейчас"/>
          </StackPanel>
        </Grid>
      </TabItem>

      <TabItem Header="Управление" Style="{StaticResource Tab}">
        <Grid Margin="10,14,10,10">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <TextBlock Grid.Row="0" Text="Сервисы кита" FontWeight="SemiBold" Margin="0,0,0,8"/>

          <ItemsControl Grid.Row="1" x:Name="services">
            <ItemsControl.ItemTemplate>
              <DataTemplate>
                <Grid Margin="0,0,0,8">
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="44"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <TextBlock Grid.Column="0" Text="{Binding Mark}" FontSize="15"/>
                  <StackPanel Grid.Column="1" VerticalAlignment="Center">
                    <TextBlock Text="{Binding Title}" FontWeight="SemiBold"/>
                    <TextBlock Style="{StaticResource Hint}" Text="{Binding Detail}"/>
                  </StackPanel>
                  <Button Grid.Column="2" Content="Перезапустить" Tag="{Binding Script}"/>
                </Grid>
              </DataTemplate>
            </ItemsControl.ItemTemplate>
          </ItemsControl>

          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,8,0,0">
            <Button x:Name="btnStartAll" Content="Запустить всё"/>
            <Button x:Name="btnStopAll" Content="Остановить всё"/>
            <Button x:Name="btnLogs" Content="Логи"/>
            <Button x:Name="btnDiag" Content="Диагностика"/>
          </StackPanel>

          <TextBlock Grid.Row="3" x:Name="serviceHint" Style="{StaticResource Hint}" Margin="0,8,0,0" Text=""/>
        </Grid>
      </TabItem>
    </TabControl>

    <TextBlock Grid.Row="2" x:Name="status" Margin="0,10,0,0" TextWrapping="Wrap" Foreground="#9AE6B4"/>

    <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="btnReload" Content="Отменить изменения"/>
      <Button x:Name="btnSave" Content="Сохранить и перезапустить" Style="{StaticResource Accent}"/>
    </StackPanel>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
$win = [System.Windows.Markup.XamlReader]::Load($reader)
try {
    $verFile = Join-Path $root 'version.txt'
    if (Test-Path -LiteralPath $verFile) {
        $kitVer = ([IO.File]::ReadAllText($verFile, [Text.Encoding]::UTF8)).Trim() -replace '^v', ''
        if ($kitVer -match '^\d+\.\d+\.\d+$') { $win.Title = 'ChatKit — настройки v' + $kitVer }
    }
} catch {}

function Get-Ctl($name) { return $win.FindName($name) }
$channel = Get-Ctl 'channel'
$widgetUrl = Get-Ctl 'widgetUrl'
$windowMode = Get-Ctl 'windowMode'
$windowSec = Get-Ctl 'windowSec'
$overlayW = Get-Ctl 'overlayW'
$overlayH = Get-Ctl 'overlayH'
$anchor = Get-Ctl 'anchor'
$marginX = Get-Ctl 'marginX'
$marginY = Get-Ctl 'marginY'
$clockOn = Get-Ctl 'clockOn'
$ttsOff = Get-Ctl 'ttsOff'
$preload = Get-Ctl 'preload'
$ttsUrl = Get-Ctl 'ttsUrl'
$ttsToken = Get-Ctl 'ttsToken'
$femaleVoices = Get-Ctl 'femaleVoices'
$maleVoices = Get-Ctl 'maleVoices'
$pauseSpeaker = Get-Ctl 'pauseSpeaker'
$pauseSame = Get-Ctl 'pauseSame'
$ttsLag = Get-Ctl 'ttsLag'
$ttsVolume = Get-Ctl 'ttsVolume'
$ttsVolumeLabel = Get-Ctl 'ttsVolumeLabel'
$ttsVolume.Add_ValueChanged({
    try {
        $ttsVolumeLabel.Text = [string][int]$ttsVolume.Value + '%'
        if ($script:skipVolumeWrite) { return }
        if (-not $script:volumeWriteTimer) {
            $script:volumeWriteTimer = New-Object System.Windows.Threading.DispatcherTimer
            $script:volumeWriteTimer.Interval = [TimeSpan]::FromMilliseconds(350)
            $script:volumeWriteTimer.Add_Tick({
                $script:volumeWriteTimer.Stop()
                try { Save-VolumeOnly ([int]$ttsVolume.Value) } catch { Write-UiLog ('volume write error: ' + $_.Exception.Message) }
            })
        }
        $script:volumeWriteTimer.Stop()
        $script:volumeWriteTimer.Start()
    } catch {}
})
$gameProcess = Get-Ctl 'gameProcess'
$gamePath = Get-Ctl 'gamePath'
$gameProcess.Add_DropDownOpened({ try { Update-GameProcessList } catch {} })
$gameProcess.Add_SelectionChanged({
    # SelectionChanged срабатывает раньше, чем ComboBox обновит Text — откладываем.
    try {
        $win.Dispatcher.BeginInvoke([System.Action]{
            try { Update-GamePath } catch {}
        }, [System.Windows.Threading.DispatcherPriority]::Background) | Out-Null
    } catch {}
})
$btnRefreshGameList = Get-Ctl 'btnRefreshGameList'
$btnRefreshGameList.Add_Click({
    try {
        Update-GameProcessList
        Set-Status ('В списке процессов: ' + @($gameProcess.ItemsSource).Count + '. Выберите игру.') 'ok'
    } catch { Set-Status ('Не удалось обновить список: ' + $_.Exception.Message) 'err' }
})
$opNick = Get-Ctl 'opNick'
$adminNicks = Get-Ctl 'adminNicks'
$services = Get-Ctl 'services'
$status = Get-Ctl 'status'
$serviceHint = Get-Ctl 'serviceHint'
$modelsList = Get-Ctl 'modelsList'
$modelsSummary = Get-Ctl 'modelsSummary'
$modelsHint = Get-Ctl 'modelsHint'

$anchor.Items.Add('К окну игры') | Out-Null
$anchor.Items.Add('К экрану') | Out-Null
$anchor.SelectedIndex = 0

$script:settings = $null
$script:gameExe = ''

function Set-Status($text, $kind) {
    $status.Text = $text
    switch ($kind) {
        'err' { $status.Foreground = [System.Windows.Media.Brushes]::Salmon }
        'warn' { $status.Foreground = [System.Windows.Media.Brushes]::Khaki }
        default { $status.Foreground = [System.Windows.Media.Brushes]::LightGreen }
    }
}

function Sort-JsonObject($obj) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [System.Collections.IList]) {
        $arr = @()
        foreach ($i in $obj) { $arr += , (Sort-JsonObject $i) }
        return , $arr
    }
    if ($obj -is [string] -or $obj -is [int] -or $obj -is [long] -or $obj -is [double] -or $obj -is [bool]) { return $obj }
    $props = @($obj.PSObject.Properties | Where-Object { $_.MemberType -eq 'NoteProperty' -or $_.MemberType -eq 'Property' })
    if ($props.Count -eq 0) { return $obj }
    $ordered = [ordered]@{}
    foreach ($n in ($props.Name | Sort-Object)) { $ordered[$n] = (Sort-JsonObject ($obj.$n)) }
    return [pscustomobject]$ordered
}

function Save-VolumeOnly([int]$value) {
    # пишем только громкость, не трогая остальные поля на диске
    try {
        $raw = [IO.File]::ReadAllText($settingsFile)
        if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
        $obj = $raw | ConvertFrom-Json
        $obj | Add-Member -NotePropertyName ttsVolume -NotePropertyValue $value -Force
        $txt = $obj | ConvertTo-Json -Depth 8
        [IO.File]::WriteAllText($settingsFile, $txt, (New-Object System.Text.UTF8Encoding($false)))
        $script:settings = $obj
        Write-UiLog ('volume saved (live): ' + $value)
    } catch { Write-UiLog ('volume save error: ' + $_.Exception.Message) }
}
function Save-SettingsJson($obj) {
    $txt = $obj | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($settingsFile, $txt, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-IntValue($box, $min, $max, $fallback, $name) {
    $v = 0
    if (-not [int]::TryParse(([string]$box.Text).Trim(), [ref]$v)) {
        throw ('«' + $name + '»: нужно целое число')
    }
    if ($v -lt $min -or $v -gt $max) { throw ('«' + $name + '»: допустимо от ' + $min + ' до ' + $max) }
    return $v
}

function Split-List($text) {
    $out = @()
    foreach ($p in (([string]$text) -split '[,;]+')) {
        $p = $p.Trim()
        if ($p) { $out += $p }
    }
    return @($out)
}

function Find-GameExe($names) {
    foreach ($n in $names) {
        if (-not $n) { continue }
        $p = Get-Process -Name $n -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($p -and $p.Path) { return $p.Path }
    }
    $pathFile = Join-Path $root 'game-path.txt'
    if (Test-Path $pathFile) {
        $x = ([IO.File]::ReadAllText($pathFile)).Trim()
        if ($x -and (Test-Path $x)) { return $x }
    }
    return ''
}

function Protect-TtsToken([string]$value) {
    $value = ([string]$value).Trim()
    if (-not $value) { return '' }
    if ($value.StartsWith('dpapi:', [System.StringComparison]::Ordinal)) { return $value }
    $plain = [System.Text.Encoding]::UTF8.GetBytes($value)
    $enc = [System.Security.Cryptography.ProtectedData]::Protect($plain, $null,
        [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    return 'dpapi:' + [Convert]::ToBase64String($enc)
}

function Unprotect-TtsToken([string]$value) {
    $value = [string]$value
    if (-not $value) { return '' }
    if (-not $value.StartsWith('dpapi:', [System.StringComparison]::Ordinal)) { return $value }
    try {
        $raw = [Convert]::FromBase64String($value.Substring(6))
        $plain = [System.Security.Cryptography.ProtectedData]::Unprotect($raw, $null,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [System.Text.Encoding]::UTF8.GetString($plain)
    } catch {
        Write-UiLog ('tts token decrypt error: ' + $_.Exception.Message)
        return ''
    }
}

function Get-GameProcessCandidates {
    # Список для выпадающего списка «Процесс игры»: текущий/сохранённые,
    # запущенные игры по характерным путям и окнам, без браузеров/лаунчеров/чатов.
    $names = @()
    $current = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
    if ($current) { $names += $current }
    if ($script:settings) {
        foreach ($n in @($script:settings.gameProcessList)) {
            $n = (([string]$n).Trim()) -replace '\.exe$', ''
            if ($n -and ($names -notcontains $n)) { $names += $n }
        }
    }

    $exclude = @(
        'explorer','chrome','msedge','firefox','opera','brave','yandex','telegram','discord',
        'lolkax','multitool','deepseek harness','steam','steamwebhelper','steamservice',
        'epicgameslauncher','epicwebhelper','obs64','obs-browser-page','gameoverlayui',
        'gameoverlayui64','unitycrashhandler64','unitycrashhandler32','crashreportclient',
        'unrealcrashreporter','crashpad_handler','crashhandler','gameinputredistservice',
        'riotclientservices','riotclientux','eadesktop','eaapp','origin',
        'ubisoftconnect','upc','galaxyclient','rockstargameslauncher','battle.net',
        'powershell','pwsh','cmd','conhost','windowsterminal','wt','winword','excel','powerpnt',
        'code','devenv','notepad','notepad++','winrar','win32calc','vlc','potplayer','spotify',
        'applicationframehost','searchhost','shellexperiencehost','startmenuexperiencehost',
        'lockapp','textinputhost','systemsettings','taskmgr','securityhealthsystray','msmpeng',
        'mpdefendercoreservice','dwm','sihost','winlogon'
    )
    $gamePathPattern = '(?i)\\(steamapps\\common|steamlibrary|epic games|gog games|gog galaxy\\games|games|riot games|solarpunk|gg|rap)\\'

    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        $pn = [string]$p.ProcessName
        if (-not $pn) { continue }
        if ($exclude -contains $pn.ToLowerInvariant()) { continue }

        $path = ''
        try { $path = [string]$p.Path } catch {}
        $hasWindow = $false
        try {
            $hasWindow = ([int]$p.MainWindowHandle -ne 0 -and -not [string]::IsNullOrWhiteSpace([string]$p.MainWindowTitle))
        } catch {}
        $isGamePath = $false
        if ($path) { $isGamePath = ($path -match $gamePathPattern) }
        if (-not ($hasWindow -or $isGamePath)) { continue }
        if ($names -notcontains $pn) { $names += $pn }
    }

    return @($names | Sort-Object)
}

function Update-GameProcessList {
    try {
        $cur = (([string]$gameProcess.Text).Trim())
        $items = @(Get-GameProcessCandidates)
        $gameProcess.ItemsSource = $items
        $idx = -1
        if ($cur) { $idx = [Array]::IndexOf($items, $cur) }
        $gameProcess.SelectedIndex = $idx
    } catch {
        Write-UiLog ('game list error: ' + $_.Exception.Message)
    }
}

function Update-GamePath {
    $proc = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
    $script:gameExe = Find-GameExe @($proc)
    $gamePath.Text = $(if ($script:gameExe) { $script:gameExe } else { 'не найдена (запусти игру один раз)' })
}

function Load-Settings {
    try {
        $raw = [IO.File]::ReadAllText($settingsFile)
        if ($raw.Length -gt 0 -and $raw[0] -eq [char]0xFEFF) { $raw = $raw.Substring(1) }
        $script:settings = $raw | ConvertFrom-Json
    } catch {
        Set-Status ('Не удалось прочитать settings.json: ' + $_.Exception.Message) 'err'
        return
    }
    $s = $script:settings

    $channel.Text = [string]$s.channel
    $widgetUrl.Text = [string]$s.chatWidgetUrl
    $api = [string]$s.chatApi
    $sec = [int]$s.overlayWindowSec
    if ($sec -gt 0) {
        $windowMode.IsChecked = $true
    } else {
        $windowMode.IsChecked = $false
        if ($api -match '[?&]limit=(\d+)') { $sec = [int]$Matches[1] }
        if ($sec -le 0) { $sec = 8 }
    }
    $windowSec.Text = [string]$sec
    $overlayW.Text = [string]$s.overlayWidth
    $overlayH.Text = [string]$s.overlayHeight
    if ($s.overlayAnchor -eq 'screen') {
        $anchor.SelectedIndex = 1
    } else {
        $anchor.SelectedIndex = 0
    }
    if ($s.PSObject.Properties['overlayMarginX'] -and $null -ne $s.overlayMarginX) { $marginX.Text = [string]$s.overlayMarginX } else { $marginX.Text = '14' }
    if ($s.PSObject.Properties['overlayMarginY'] -and $null -ne $s.overlayMarginY) { $marginY.Text = [string]$s.overlayMarginY } else { $marginY.Text = '10' }
    $clockOn.IsChecked = ($s.overlayClock -ne $false)

    $ttsOff.IsChecked = ($s.ttsEnabled -eq $false)
    $preload.IsChecked = ($s.ttsPreload -ne $false)
    $ttsUrl.Text = [string]$s.ttsUrl
    $ttsToken.Password = Unprotect-TtsToken ([string]$s.ttsToken)
    $femaleVoices.Text = (@($s.femaleVoices) -join ', ')
    $maleVoices.Text = (@($s.maleVoices) -join ', ')

    $ps = [int]$s.pauseBetweenSpeakersMs
    if ($ps -le 0) { $ps = 900 }
    $psame = [int]$s.pauseBetweenSameMs
    if ($psame -lt 0) { $psame = 150 }
    $pauseSpeaker.Text = [string]$ps
    $pauseSame.Text = [string]$psame
    $lag = 0
    if ($s.PSObject.Properties['ttsMaxLagSec']) { $lag = [int]$s.ttsMaxLagSec }
    $ttsLag.Text = [string]$lag
    $vol = 100
    if ($s.PSObject.Properties['ttsVolume']) { $vol = [int]$s.ttsVolume }
    if ($vol -lt 0) { $vol = 0 }
    if ($vol -gt 100) { $vol = 100 }
    $script:skipVolumeWrite = $true
    $ttsVolume.Value = $vol
    $script:skipVolumeWrite = $false
    $ttsVolumeLabel.Text = [string]$vol + '%'

    $proc = [string]$s.gameProcess
    if (-not $proc -and $s.gameProcessList) { $proc = @($s.gameProcessList)[0] }
    $gameProcess.Text = $proc
    Update-GameProcessList
    $script:gameExe = Find-GameExe @($proc)
    $streamers = @()
    if ($s.overlayStreamers) { $streamers = @($s.overlayStreamers) }
    elseif ($s.overlayOperatorNick) { $streamers = @([string]$s.overlayOperatorNick) }
    $admins = @()
    if ($s.overlayAdmins) { $admins = @($s.overlayAdmins) }
    $opNick.Text = ($streamers -join ', ')
    $adminNicks.Text = ($admins -join ', ')
    $gamePath.Text = $(if ($script:gameExe) { $script:gameExe } else { 'не найдена (запусти игру один раз)' })

    $script:probe = @{}
    if ($s.voiceProbe) { foreach ($p in $s.voiceProbe.PSObject.Properties) { $script:probe[([string]$p.Name).ToLower()] = [string]$p.Value } }
    if ($modelsList) { Refresh-Models }
    Set-Status ('Настройки загружены из settings.json') 'ok'
}

# ---------- модели и тембры ----------
$script:Tember = @{
    'irina' = 'тёплый женский, спокойный'
    'baya' = 'тёплый женский, та же модель irina, чуть медленнее'
    'kseniya' = 'женский, модель irina, темп 1.04'
    'denis' = 'мужской, ровный'
    'aidar' = 'мужской, модель denis'
    'dmitri' = 'мужской, низкий'
    'eugene' = 'мужской, модель dmitri'
    'ruslan' = 'мужской, глубокий'
    'ikaros' = 'женский, мягкий (mari)'
    'mari' = 'женский, мягкий (mari)'
    'nymph' = 'женский, лёгкий (sova)'
    'sova' = 'женский, лёгкий (sova)'
    'astraea' = 'женский, светлый (april)'
    'april' = 'женский, светлый (april)'
    'chaos' = 'женский, энергичный (kat)'
    'kat' = 'женский, энергичный (kat)'
    'xenia' = 'женский, спокойный (fr)'
    'fr' = 'женский, спокойный (fr)'
    'sohara' = 'женский, низковатый (terra)'
    'terra' = 'женский, низковатый (terra)'
    'tomoki' = 'мужской, живой (g6000)'
    'g6000' = 'мужской, живой (g6000)'
    'sugata' = 'мужской, спокойный (nara)'
    'nara' = 'мужской, спокойный (nara)'
    'eishiro' = 'мужской, чёткий (dict)'
    'dict' = 'мужской, чёткий (dict)'
    'daedalus' = 'мужской, размеренный (igm)'
    'igm' = 'мужской, размеренный (igm)'
    'minos' = 'мужской, средний (pvo)'
    'pvo' = 'мужской, средний (pvo)'
    'tomozo' = 'мужской, начитанный (sushkov)'
    'sushkov' = 'мужской, начитанный (sushkov)'
}
$script:TemberByModel = @{
    'ru_RU-irina-medium' = 'тёплый женский, спокойный'
    'ru_RU-denis-medium' = 'мужской, ровный'
    'ru_RU-dmitri-medium' = 'мужской, низкий'
    'ru_RU-ruslan-medium' = 'мужской, глубокий'
    'ru_RU-mari-medium_epoch6399' = 'женский, мягкий'
    'ru_RU-sova200-medium' = 'женский, лёгкий'
    'ru_RU-april682-medium' = 'женский, светлый'
    'ru_RU-kat580-medium' = 'женский, энергичный'
    'ru_RU-fr6800-medium' = 'женский, спокойный'
    'ru_RU-terra5871-medium' = 'женский, низковатый'
    'ru_RU-g6000-medium' = 'мужской, живой'
    'ru_RU-nara426-medium' = 'мужской, спокойный'
    'ru_RU-dict-medium_epoch3874' = 'мужской, чёткий'
    'ru_RU-igm3804-medium' = 'мужской, размеренный'
    'ru_RU-pvo240-medium' = 'мужской, средний'
    'ru_RU-sushkov_v4-medium' = 'мужской, начитанный'
}

function Get-TtsBase($url) {
    try { return (New-Object System.Uri((New-Object System.Uri($url)), '/tts/')).AbsoluteUri } catch { return 'https://georoot.su/tts/' }
}

$script:health = $null
$script:probe = @{}

function Get-ModelsBase {
    $u = (([string]$ttsUrl.Text).Trim())
    if (-not ($u -match '^https?://')) { $u = 'https://georoot.su/tts/synthesize' }
    return (Get-TtsBase $u)
}

function Test-Voice($voice) {
    $base = Get-ModelsBase
    $url = (New-Object System.Uri((New-Object System.Uri($base)), 'synthesize')).AbsoluteUri
    $body = @{ text = 'Проверка голоса'; voice = $voice; sample_rate = 24000 } | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = 'POST'
    $req.ContentType = 'application/json'
    $req.Timeout = 20000
    $req.Headers.Add('X-TTS-Token', [string]$ttsToken.Password)
    try {
        $stream = $req.GetRequestStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Close()
        $resp = $req.GetResponse()
        $resp.Close()
        return 'ok'
    } catch {
        try { if ($_.Exception.Response) { return ('http ' + [int]$_.Exception.Response.StatusCode) } } catch {}
        return 'нет ответа'
    }
}

function New-ModelRows {
    $rows = @()
    $h = $script:health
    if (-not $h -or -not $h.voice_map) { return $rows }
    $loaded = @($h.loaded)
    $maxCustom = [int]$h.max_custom_voices
    foreach ($p in $h.voice_map.PSObject.Properties) {
        $v = [string]$p.Name
        $model = [string]$p.Value.model
        $kind = [string]$p.Value.data
        $status = 'на сервере'
        if ($kind -eq 'custom') {
            if ($loaded -contains ('custom:' + $model)) { $status = 'в памяти' }
            elseif ($maxCustom -le 0) { $status = 'нет свободного слота' }
            else { $status = 'подгрузится' }
        }
        $probe = if ($script:probe.ContainsKey($v.ToLower())) { $script:probe[$v.ToLower()] } else { '' }
        if ($probe -eq 'fail') { $status = 'не отвечает' }
        $vl = $v.ToLower()
        $chatOn = $true
        if ($script:voiceKindsCache.ContainsKey($vl)) { $chatOn = ($script:voiceKindsCache[$vl] -ne 'off') }
        elseif ($script:femaleCache -contains $v -or $script:maleCache -contains $v) { $chatOn = $true }
        else { $chatOn = $false }
        $chat = 'да'
        if (-not $chatOn) { $chat = 'выкл' }
        if ($script:probe.ContainsKey($vl) -and $script:probe[$vl] -eq 'fail') { $chat = 'нет' }
        $t = ''
        if ($script:Tember.ContainsKey($v.ToLower())) { $t = $script:Tember[$v.ToLower()] }
        elseif ($script:TemberByModel.ContainsKey($model)) { $t = $script:TemberByModel[$model] }
        $rows += [pscustomobject]@{
            Voice = $v
            Timbre = $t
            Model = $model -replace '^ru_RU-', '' -replace '-medium.*$', ''
            Chat = $chat
            Status = $status
            Kind = $kind
            On = $chatOn
        }
    }
    return @($rows | Sort-Object Kind, Voice)
}

function Refresh-Models {
    # текущее состояние берём из формы, чтобы обновление списка не теряло несохранённые правки
    if (-not $script:voiceKindsCache) { $script:voiceKindsCache = @{} }
    $script:femaleCache = @(Split-List $femaleVoices.Text)
    $script:maleCache = @(Split-List $maleVoices.Text)
    if ($null -eq $script:probe) { $script:probe = @{} }
    $base = Get-ModelsBase
    try {
        $script:health = (New-Object System.Net.WebClient).DownloadString((New-Object System.Uri((New-Object System.Uri($base)), 'health')).AbsoluteUri) | ConvertFrom-Json
    } catch {
        $script:health = $null
        $modelsSummary.Text = 'Сервер TTS недоступен: ' + $_.Exception.Message
        $modelsSummary.Foreground = [System.Windows.Media.Brushes]::Salmon
        $modelsList.ItemsSource = $null
        return
    }
    $voiceCount = @($script:health.voices).Count
    $custom = @($script:health.voice_map.PSObject.Properties | Where-Object { $_.Value.data -eq 'custom' }).Count
    $stock = $voiceCount - $custom
    $loadedCustom = @(@($script:health.loaded) | Where-Object { $_ -like 'custom:*' }).Count
    $modelsSummary.Text = ('Движок ' + $script:health.engine + ', голосов ' + $voiceCount + ' (стандартных ' + $stock + ', своих ' + $custom + '). В памяти: ' + $loadedCustom + ' из ' + $script:health.max_custom_voices + ' своих моделей. Свои модели сервер подгружает при первом сообщении и вытесняет давно неиспользуемые.')
    $modelsSummary.Foreground = [System.Windows.Media.Brushes]::LightGreen
    $modelsList.ItemsSource = (New-ModelRows)
}

function Get-VoiceGender($voiceName) {
    # пол голоса: сначала явная пометка из voiceKinds, потом список, потом стандартные голоса
    $v = [string]$voiceName
    $vl = $v.ToLower()
    if ($script:voiceKindsCache -and $script:voiceKindsCache.ContainsKey($vl)) {
        $k = [string]$script:voiceKindsCache[$vl]
        if ($k -eq 'female' -or $k -eq 'f') { return 'f' }
        if ($k -eq 'male' -or $k -eq 'm') { return 'm' }
    }
    if ($script:femaleCache -contains $v) { return 'f' }
    if ($script:maleCache -contains $v) { return 'm' }
    if (@('baya', 'kseniya', 'irina', 'tatyana') -contains $vl) { return 'f' }
    if (@('aidar', 'denis', 'dmitri', 'eugene', 'ruslan') -contains $vl) { return 'm' }
    if ($script:Tember -and $script:Tember.ContainsKey($vl)) {
        $t = [string]$script:Tember[$vl]
        if ($t -match '^\s*жен') { return 'f' }
        if ($t -match '^\s*муж') { return 'm' }
    }
    return $null
}

function Update-VoiceListsText {
    $femaleVoices.Text = (@($script:femaleCache) -join ', ')
    $maleVoices.Text = (@($script:maleCache) -join ', ')
}

function Ask-VoiceGender($voiceName) {
    $script:dlgGender = ''
    $dlg = New-Object System.Windows.Window
    $dlg.Title = 'Голос в чате'
    $dlg.Width = 430
    $dlg.Height = 200
    $dlg.WindowStyle = 'ToolWindow'
    $dlg.ResizeMode = 'NoResize'
    $dlg.WindowStartupLocation = 'CenterOwner'
    $dlg.Owner = $win
    $dlg.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(255, 18, 23, 31))
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = New-Object System.Windows.Thickness 18
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = 'Голос «' + $voiceName + '» ещё не привязан к чату. Кого им озвучивать?'
    $tb.TextWrapping = 'Wrap'
    $tb.Foreground = [System.Windows.Media.Brushes]::White
    $tb.Margin = New-Object System.Windows.Thickness 0, 0, 0, 14
    [void]$sp.Children.Add($tb)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    $btnF = New-Object System.Windows.Controls.Button
    $btnF.Content = 'Женский голос'
    $btnF.Padding = New-Object System.Windows.Thickness 12, 6, 12, 6
    $btnF.Margin = New-Object System.Windows.Thickness 0, 0, 8, 0
    $btnF.Add_Click({ $script:dlgGender = 'f'; $dlg.Close() })
    $btnM = New-Object System.Windows.Controls.Button
    $btnM.Content = 'Мужской голос'
    $btnM.Padding = New-Object System.Windows.Thickness 12, 6, 12, 6
    $btnM.Margin = New-Object System.Windows.Thickness 0, 0, 8, 0
    $btnM.Add_Click({ $script:dlgGender = 'm'; $dlg.Close() })
    $btnC = New-Object System.Windows.Controls.Button
    $btnC.Content = 'Отмена'
    $btnC.Padding = New-Object System.Windows.Thickness 12, 6, 12, 6
    $btnC.Add_Click({ $script:dlgGender = ''; $dlg.Close() })
    [void]$row.Children.Add($btnF)
    [void]$row.Children.Add($btnM)
    [void]$row.Children.Add($btnC)
    [void]$sp.Children.Add($row)
    $dlg.Content = $sp
    [void]$dlg.ShowDialog()
    if ($script:dlgGender -eq 'f') { return 'f' }
    if ($script:dlgGender -eq 'm') { return 'm' }
    return $null
}

function Set-VoiceChatState($on) {
    Write-UiLog ('voice chat click: on=' + $on)
    $row = $modelsList.SelectedItem
    Write-UiLog ('voice chat row: ' + $(if ($row) { [string]$row.Voice } else { 'null' }))
    if (-not $row) { Set-Status 'Выберите голос в списке' 'warn'; return }
    $voiceName = [string]$row.Voice
    $v = $voiceName.ToLower()
    if (-not $script:voiceKindsCache) { $script:voiceKindsCache = @{} }
    if (-not $script:femaleCache) { $script:femaleCache = @() }
    if (-not $script:maleCache) { $script:maleCache = @() }

    if (-not $on) {
        $script:voiceKindsCache[$v] = 'off'
        $script:femaleCache = @($script:femaleCache | Where-Object { $_ -ne $voiceName })
        $script:maleCache = @($script:maleCache | Where-Object { $_ -ne $voiceName })
        Update-VoiceListsText
        $modelsList.ItemsSource = (New-ModelRows)
        Set-Status ('«' + $voiceName + '»: выключен для чата. Сохраните настройки и перезапустите озвучку.') 'ok'
        return
    }

    $g = Get-VoiceGender $voiceName
    if (-not $g) {
        $g = Ask-VoiceGender $voiceName
        if (-not $g) { Set-Status ('«' + $voiceName + '»: включение отменено') 'warn'; return }
    }
    if ($script:voiceKindsCache.ContainsKey($v)) { $script:voiceKindsCache.Remove($v) }
    $script:voiceKindsCache[$v] = $(if ($g -eq 'f') { 'female' } else { 'male' })
    if ($g -eq 'f') {
        if (-not ($script:femaleCache -contains $voiceName)) { $script:femaleCache = @($script:femaleCache) + $voiceName }
        $script:maleCache = @($script:maleCache | Where-Object { $_ -ne $voiceName })
    } else {
        if (-not ($script:maleCache -contains $voiceName)) { $script:maleCache = @($script:maleCache) + $voiceName }
        $script:femaleCache = @($script:femaleCache | Where-Object { $_ -ne $voiceName })
    }
    Update-VoiceListsText
    $modelsList.ItemsSource = (New-ModelRows)
    $kind = $(if ($g -eq 'f') { 'женский' } else { 'мужской' })
    Set-Status ('«' + $voiceName + '»: включён для чата (' + $kind + '). Сохраните настройки и перезапустите озвучку.') 'ok'
}

function Collect-Settings {
    $proc = (([string]$gameProcess.Text).Trim())
    if (-not $proc) { throw '«Процесс игры» не может быть пустым' }
    if ($proc -match '\.exe$') { $proc = $proc.Substring(0, $proc.Length - 4) }

    $female = Split-List $femaleVoices.Text
    $male = Split-List $maleVoices.Text
    if ($female.Count -eq 0 -and $male.Count -eq 0) { throw 'Укажите хотя бы один голос' }

    $url = (([string]$ttsUrl.Text).Trim())
    if (-not ($url -match '^https?://')) { throw 'Адрес TTS должен начинаться с http:// или https://' }

    $chan = (([string]$channel.Text).Trim()) -replace '[^\w\-.]', ''
    $widget = (([string]$widgetUrl.Text).Trim())
    if ($widget -and ($widget -notmatch '^https?://')) { $widget = 'http://' + $widget }
    if ($widget -and ($widget -notmatch '^https?://')) { throw 'Ссылка на чат должна начинаться с http:// или https://' }
    if (-not $chan -and -not $widget) { throw 'Укажите канал VK или ссылку на чат (виджет)' }

    $keep = -not [bool]$windowMode.IsChecked
    $sec = Get-IntValue $windowSec 1 60 'секунд' -name 'Окно показа'
    $limit = $sec
    $apiUrl = [string]$script:settings.chatApi
    if ($chan) { $apiUrl = 'https://api.live.vkvideo.ru/v8/channel/' + $chan + '/slot/default/chat/messages?limit=' + $limit + '&order=desc' }

    $s = $script:settings
    $upd = [ordered]@{}
    foreach ($p in $s.PSObject.Properties) { $upd[$p.Name] = $p.Value }

    $upd['channel'] = $chan
    $upd['chatApi'] = $apiUrl
    $upd['chatWidgetUrl'] = $widget
    $upd['overlayWindowSec'] = $(if ($keep) { 0 } else { $sec })
    $upd['overlayWidth'] = Get-IntValue $overlayW 320 1920 'ширины' -name 'Ширина панели'
    $upd['overlayHeight'] = Get-IntValue $overlayH 160 1080 'высоты' -name 'Высота панели'
    $upd['overlayAnchor'] = $(if ($anchor.SelectedIndex -eq 1) { 'screen' } else { 'game' })
    $upd['overlayMarginX'] = Get-IntValue $marginX 0 200 'отступа X' -name 'Отступ по X'
    $upd['overlayMarginY'] = Get-IntValue $marginY 0 200 'отступа Y' -name 'Отступ по Y'
    $upd['overlayClock'] = [bool]$clockOn.IsChecked

    $upd['ttsEnabled'] = (-not [bool]$ttsOff.IsChecked)
    $voiceKinds = [ordered]@{}
    if ($script:voiceKindsCache) { foreach ($k in $script:voiceKindsCache.Keys) { $voiceKinds[$k] = $script:voiceKindsCache[$k] } }
    $voiceProbe = [ordered]@{}
    if ($script:probe) { foreach ($k in $script:probe.Keys) { $voiceProbe[$k] = $script:probe[$k] } }
    $upd['voiceKinds'] = [pscustomobject]$voiceKinds
    $upd['voiceProbe'] = [pscustomobject]$voiceProbe
    $upd['ttsPreload'] = [bool]$preload.IsChecked
    $upd['ttsUrl'] = $url
    $upd['ttsToken'] = Protect-TtsToken (([string]$ttsToken.Password).Trim())
    $upd['femaleVoices'] = @($female)
    $upd['maleVoices'] = @($male)
    $upd['femaleVoices'] = @($upd['femaleVoices'] | Where-Object { -not ($voiceKinds.Contains($_) -and $voiceKinds[$_] -eq 'off') })
    $upd['maleVoices'] = @($upd['maleVoices'] | Where-Object { -not ($voiceKinds.Contains($_) -and $voiceKinds[$_] -eq 'off') })
    $upd['pauseBetweenSpeakersMs'] = Get-IntValue $pauseSpeaker 0 10000 'паузы' -name 'Пауза между людьми'
    $upd['pauseBetweenSameMs'] = Get-IntValue $pauseSame 0 10000 'паузы' -name 'Пауза при одном человеке'
    $upd['ttsMaxLagSec'] = Get-IntValue $ttsLag 0 600 'секунд' -name 'Отставание'
    $upd['ttsVolume'] = [int]$ttsVolume.Value

    $upd['gameProcess'] = $proc
    $upd['gameProcessList'] = @($proc)
    $streamers = @(Split-List $opNick.Text)
    $admins = @(Split-List $adminNicks.Text)
    $upd['overlayStreamers'] = @($streamers)
    $upd['overlayAdmins'] = @($admins)
    $upd['overlayOperatorNick'] = $(if ($streamers.Count -gt 0) { [string]$streamers[0] } else { '' })

    return [pscustomobject]$upd
}

# ---------- процессы ----------
function Get-KitProcesses {
    # командную строку чужих процессов StartInfo.Arguments не отдаёт — берём из CIM
    $result = @{}
    try { $all = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" } catch { $all = @() }
    foreach ($p in @($all)) {
        $cmd = [string]$p.CommandLine
        if (-not $cmd) { continue }
        if ($cmd -match 'settings\.ps1') { continue }
        foreach ($name in $scripts) {
            if ($cmd.IndexOf($name, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $result[$name] = [int]$p.ProcessId
                break
            }
        }
    }
    return $result
}

function Test-IsGameRunning($name) {
    if (-not $name) { return $false }
    return [bool]([System.Diagnostics.Process]::GetProcessesByName($name).Length -gt 0)
}

function Update-Services {
    $running = Get-KitProcesses
    $list = @()
    foreach ($s in $scripts) {
        $procId = $running[$s]
        $runningNow = [bool]$procId
        $detail = 'остановлен'
        if ($s -eq 'game-borderless.ps1') {
            $game = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
            if ($runningNow) {
                if (Test-IsGameRunning $game) { $detail = 'работает, игра запущена' } else { $detail = 'работает, игра не запущена' }
            } else {
                $detail = 'остановлен (включается с игрой)'
            }
        } elseif ($runningNow) {
            $detail = 'работает, PID ' + $procId
        }
        $mark = [string][char]0x25CF
        if (-not $runningNow) { $mark = [string][char]0x25CB }
        $list += [pscustomobject]@{ Mark = $mark; Title = $scriptNames[$s]; Detail = $detail; Script = $s }
    }
    try { $services.ItemsSource = $list } catch {}
}

function Start-One($name, $quiet) {
    $path = Join-Path $root $name
    if (-not (Test-Path $path)) { Write-UiLog ('missing script: ' + $name); return $false }
    if ($name -eq 'game-borderless.ps1' -and -not $quiet) {
        $game = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
        if (-not $game -or -not (Test-IsGameRunning $game)) { return $true }
    }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $path + '"'
    try {
        $proc = Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList $argLine -WindowStyle Hidden -PassThru
    } catch {
        Write-UiLog ('start error ' + $name + ': ' + $_.Exception.Message)
        return $false
    }
    Start-Sleep -Milliseconds 700
    if ($proc -and -not $proc.HasExited) { Write-UiLog ('started ' + $name + ' pid=' + $proc.Id); return $true }
    Write-UiLog ('FAILED to start ' + $name)
    return $false
}

function Stop-One($name) {
    try { $all = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" } catch { $all = @() }
    $ids = @()
    foreach ($p in @($all)) {
        $cmd = [string]$p.CommandLine
        if (-not $cmd) { continue }
        if ($cmd -match 'settings\.ps1') { continue }
        if ($cmd.IndexOf($name, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            try {
                Stop-Process -Id ([int]$p.ProcessId) -Force -ErrorAction Stop
                Write-UiLog ('stopped ' + $name + ' pid=' + $p.ProcessId)
                $ids += [int]$p.ProcessId
            } catch {}
        }
    }
    foreach ($id in $ids) {
        for ($i = 0; $i -lt 30; $i++) {
            if (-not (Get-Process -Id $id -ErrorAction SilentlyContinue)) { break }
            Start-Sleep -Milliseconds 100
        }
    }
}

function Stop-AllKit {
    foreach ($s in $scripts) { Stop-One $s }
}

function Start-AllKit {
    $bad = @()
    foreach ($s in $scripts) {
        if (-not (Start-One $s $true)) { $bad += $s }
        Start-Sleep -Milliseconds 250
    }
    return @($bad)
}

function Restart-One($name) {
    Stop-One $name
    Start-Sleep -Milliseconds 400
    return (Start-One $name $false)
}

# ---------- обработчики ----------
$win.Add_Loaded({
    Write-UiLog 'loaded event'
    Load-Settings
    Write-UiLog ('load done: ' + $status.Text)
    Update-Services
    Write-UiLog 'services done'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $pathKnown = [bool]$script:gameExe
    if ((Test-IsGameRunning (([string]$gameProcess.Text).Trim())) -and $pathKnown) {
        $serviceHint.Text = 'Игра сейчас запущена: флаг оконного режима применится только при следующем запуске игры. Оверлей уже работает.'
    }
})

$btnReload = Get-Ctl 'btnReload'
$btnReload.Add_Click({ Load-Settings; Update-Services })

$timer = New-Object System.Windows.Threading.DispatcherTimer
$script:ttsPreviewTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ttsPreviewTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$script:ttsPreviewTimer.Add_Tick({
    try {
        $job = $script:ttsPreviewJob
        if (-not $job) { $script:ttsPreviewTimer.Stop(); return }
        if ($job.State -eq 'Running' -or $job.State -eq 'NotStarted') {
            if (((Get-Date) - $script:ttsPreviewStartedAt).TotalSeconds -gt 60) {
                Stop-Job $job -ErrorAction SilentlyContinue
                Remove-Job $job -Force -ErrorAction SilentlyContinue
                $script:ttsPreviewJob = $null
                $script:ttsPreviewTimer.Stop()
                Set-Status ('«' + $script:ttsPreviewVoice + '» не ответил за 60 секунд.') 'err'
            }
            return
        }
        $state = $job.State
        Receive-Job $job -ErrorAction SilentlyContinue | Out-Null
        Remove-Job $job -Force -ErrorAction SilentlyContinue
        $script:ttsPreviewJob = $null
        $script:ttsPreviewTimer.Stop()
        $log = Join-Path $logDir 'chat-tts.log'
        $tail = @()
        if (Test-Path $log) { $tail = @(Get-Content $log -Encoding UTF8 -Tail 4) }
        if ($tail -match 'preview ok') {
            Set-Status ('«' + $script:ttsPreviewVoice + '» прозвучал.') 'ok'
            $script:probe[([string]$script:ttsPreviewVoice).ToLower()] = 'ok'
        } else {
            $script:probe[([string]$script:ttsPreviewVoice).ToLower()] = 'fail'
            Set-Status ('«' + $script:ttsPreviewVoice + '» не прозвучал (' + $state + '): ' + ($tail -join ' | ')) 'err'
        }
        try { $modelsList.ItemsSource = (New-ModelRows) } catch {}
    } catch {
        Write-UiLog ('preview tick error: ' + $_.Exception.Message)
    }
})
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({ Update-Services })
$timer.Start()

$btnOverlayTest = Get-Ctl 'btnOverlayTest'
$btnOverlayTest.Add_Click({
    $p = Join-Path $root 'chat-overlay.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $p + '" -Test'
    $proc = Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList $argLine -WindowStyle Hidden -PassThru
    Set-Status 'Тестовое окно чата показано. Оно закрывается как только закроете его окно или завершите процесс.' 'ok'
})

$script:ttsTestJob = $null
$script:ttsTestTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ttsTestTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$script:ttsTestTimer.Add_Tick({
    try {
        $job = $script:ttsTestJob
        if (-not $job) { $script:ttsTestTimer.Stop(); return }
        if ($job.State -eq 'Running' -or $job.State -eq 'NotStarted') {
            if (((Get-Date) - $script:ttsTestStartedAt).TotalSeconds -gt 90) {
                Stop-Job $job -ErrorAction SilentlyContinue
                Remove-Job $job -Force -ErrorAction SilentlyContinue
                $script:ttsTestJob = $null
                $script:ttsTestTimer.Stop()
                $btnTtsTest.IsEnabled = $true
                $btnTtsTest.Content = 'Проверить голос'
                Set-Status 'Тест голоса не завершился за 90 секунд — сервер TTS не ответил.' 'err'
            }
            return
        }
        $jobState = $job.State
        $jobOutput = @()
        try { $jobOutput = Receive-Job $job -ErrorAction SilentlyContinue } catch {}
        Remove-Job $job -Force -ErrorAction SilentlyContinue
        $script:ttsTestJob = $null
        $script:ttsTestTimer.Stop()
        $btnTtsTest.IsEnabled = $true
        $btnTtsTest.Content = 'Проверить голос'

        $log = Join-Path $logDir 'chat-tts.log'
        $tail = @()
        if (Test-Path $log) { $tail = @(Get-Content $log -Encoding UTF8 -Tail 6) }
        $line = @($tail | Where-Object { $_ -match 'test ok|test failed|tts http error|test voice=' })
        if ($tail -match 'test ok') {
            Set-Status 'Тест прошёл: фраза прочитана. Если звука не было — проверьте наушники/колонки.' 'ok'
        } else {
            $why = if ($line.Count -gt 0) { $line -join ' | ' } else { $jobOutput -join ' ' }
            Set-Status ('Тест не прошёл (' + $jobState + '). ' + $why) 'err'
        }
        Write-UiLog ('tts test finished: ' + $jobState)
    } catch {
        Write-UiLog ('tts test tick error: ' + $_.Exception.Message)
    }
})
$btnTtsTest = Get-Ctl 'btnTtsTest'
$btnTtsTest.Add_Click({
    try {
        if ($script:ttsTestJob -and $script:ttsTestJob.State -eq 'Running') {
            Set-Status 'Тест уже идёт, подождите...' 'warn'
            return
        }
        $log = Join-Path $logDir 'chat-tts.log'
        $script:ttsTestLogLen = 0
        if (Test-Path $log) { $script:ttsTestLogLen = (Get-Item $log).Length }

        $script:ttsTestJob = Start-Job -ScriptBlock {
            param($dir)
            & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $dir 'chat-tts.ps1') -Test
        } -ArgumentList $root
        $script:ttsTestStartedAt = Get-Date

        $btnTtsTest.IsEnabled = $false
        $btnTtsTest.Content = 'Читаю...'
        Set-Status 'Синтезирую и читаю тестовую фразу...' 'ok'
        if ($script:ttsTestTimer) { $script:ttsTestTimer.Start() }
    } catch {
        Set-Status ('Не удалось запустить тест голоса: ' + $_.Exception.Message) 'err'
        Write-UiLog ('tts test error: ' + $_.Exception.Message)
        $btnTtsTest.IsEnabled = $true
        $btnTtsTest.Content = 'Проверить голос'
    }
})
$btnVoices = Get-Ctl 'btnVoices'
$btnVoices.Add_Click({
    try {
        $u = (([string]$ttsUrl.Text).Trim())
        $health = (New-Object System.Uri((New-Object System.Uri($u)), '/tts/health')).AbsoluteUri
        $h = (New-Object System.Net.WebClient).DownloadString($health) | ConvertFrom-Json
        $loaded = if ($h.loaded) { (@($h.loaded) -join ', ') } else { 'никто' }
        Set-Status ('Сервер ' + $h.status + ', движок ' + $h.engine + '. В памяти: ' + $loaded + '. Всего голосов: ' + @($h.voices).Count + '.') 'ok'
    } catch {
        Set-Status ('Сервер TTS недоступен: ' + $_.Exception.Message) 'err'
    }
})

$btnPrepare = Get-Ctl 'btnPrepare'
$btnPrepare.Add_Click({
    $proc = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
    if (Test-IsGameRunning $proc) {
        Set-Status 'Закройте Enshrouded полностью и повторите: подготовка меняет файл конфигурации игры.' 'warn'
        return
    }
    Set-Status 'Готовлю игру...' 'ok'
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p = Join-Path $root 'game-window-fix.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $p + '" -Setup'
    $pr = Start-Process -FilePath $ps -ArgumentList $argLine -WindowStyle Hidden -PassThru
    $pr.WaitForExit(20000) | Out-Null
    $log = Join-Path $logDir 'game-window-fix.log'
    $tail = @()
    if (Test-Path $log) { $tail = Get-Content $log -Encoding UTF8 -Tail 3 }
    Set-Status ('Подготовка выполнена. ' + ($tail -join ' | ')) 'ok'
})

$btnBorderless = Get-Ctl 'btnBorderless'
$btnBorderless.Add_Click({
    $running = Get-KitProcesses
    if ($running['game-borderless.ps1']) {
        Set-Status 'Игра без рамки уже работает.' 'ok'
        return
    }
    $game = (([string]$gameProcess.Text).Trim()) -replace '\.exe$', ''
    if ($game -and -not (Test-IsGameRunning $game)) {
        Set-Status 'Игра не запущена: без рамки включится, когда игра стартует.' 'warn'
    }
    Start-One 'game-borderless.ps1' $true | Out-Null
    Set-Status 'Режим «без рамки» активен.' 'ok'
    Update-Services
})

$btnStartAll = Get-Ctl 'btnStartAll'
$btnStartAll.Add_Click({
    $btnStartAll.IsEnabled = $false
    try {
        Stop-AllKit
        Start-Sleep -Milliseconds 500
        Start-AllKit
        Set-Status 'Все сервисы запущены.' 'ok'
    } finally {
        $btnStartAll.IsEnabled = $true
        Update-Services
    }
})

$btnStopAll = Get-Ctl 'btnStopAll'
$btnStopAll.Add_Click({
    Stop-AllKit
    Set-Status 'Все сервисы остановлены.' 'ok'
    Update-Services
})

$btnLogs = Get-Ctl 'btnLogs'
$btnLogs.Add_Click({ Start-Process $logDir })

$btnDiag = Get-Ctl 'btnDiag'
$btnDiag.Add_Click({
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p = Join-Path $root 'diagnose.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $p + '"'
    $pr = Start-Process -FilePath $ps -ArgumentList $argLine -WindowStyle Hidden -PassThru
    Set-Status 'Диагностика запущена: файл ChatKit-diagnostics.txt появится на рабочем столе.' 'ok'
})

$win.AddHandler([System.Windows.Controls.Button]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($sender, $e)
    if ($sender -is [System.Windows.Controls.Button] -and $sender.Tag) {
        $name = [string]$sender.Tag
        $ok = Restart-One $name
        Set-Status ($(if ($ok) { 'Перезапущен: ' } else { 'Не удалось перезапустить: ' }) + $scriptNames[$name]) $(if ($ok) { 'ok' } else { 'err' })
        Update-Services
    }
}, $true)

$btnSave = Get-Ctl 'btnSave'
$btnCheckAll = Get-Ctl 'btnCheckAll'
$btnCheckAll.Add_Click({
    $rows = @($modelsList.ItemsSource)
    if ($rows.Count -eq 0) { Set-Status 'Сначала загрузите список (сервер недоступен?)' 'warn'; return }
    $btnCheckAll.IsEnabled = $false
    $btnCheckAll.Content = 'Проверяю...'
    $win.Dispatcher.Invoke([System.Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
    $idx = 0
    foreach ($r in $rows) {
        $idx++
        $btnCheckAll.Content = 'Проверяю ' + $idx + '/' + $rows.Count
        $win.Dispatcher.Invoke([System.Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
        $res = Test-Voice $r.Voice
        $script:probe[([string]$r.Voice).ToLower()] = $(if ($res -eq 'ok') { 'ok' } else { 'fail' })
    }
    $modelsList.ItemsSource = (New-ModelRows)
    $btnCheckAll.IsEnabled = $true
    $btnCheckAll.Content = 'Проверить все'
    $bad = @($script:probe.GetEnumerator() | Where-Object { $_.Value -ne 'ok' }).Count
    Set-Status ('Проверка завершена: не ответили ' + $bad + ' из ' + $rows.Count + '. Результат сохранится вместе с настройками.') 'ok'
})

$btnUseInChat = Get-Ctl 'btnUseInChat'
$btnUseInChat.Add_Click({ Set-VoiceChatState $true })

$btnMute = Get-Ctl 'btnMute'
$btnMute.Add_Click({ Set-VoiceChatState $false })

$modelsList.Add_MouseDoubleClick({
    try {
        $row = $modelsList.SelectedItem
        if (-not $row) { return }
        $v = [string]$row.Voice
        if ($script:ttsPreviewJob -and $script:ttsPreviewJob.State -eq 'Running') {
            Set-Status 'Уже звучит другой голос, подождите...' 'warn'
            return
        }
        $say = 'Привет! Так звучит голос ' + $v + ' в чате.'
        $script:ttsPreviewJob = Start-Job -ScriptBlock {
            param($dir, $voice, $text)
            & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $dir 'chat-tts.ps1') -Voice $voice -SampleText $text
        } -ArgumentList $root, $v, $say
        $script:ttsPreviewVoice = $v
        $script:ttsPreviewStartedAt = Get-Date
        Set-Status ('Слушаю «' + $v + '»...') 'ok'
        if ($script:ttsPreviewTimer) { $script:ttsPreviewTimer.Start() }
    } catch {
        Set-Status ('Не удалось прослушать голос: ' + $_.Exception.Message) 'err'
        Write-UiLog ('preview error: ' + $_.Exception.Message)
    }
})
$btnSave.Add_Click({
    try {
        $obj = Collect-Settings
    } catch {
        Set-Status ('Не сохранено: ' + $_.Exception.Message) 'err'
        return
    }
    try {
        if (Test-Path $settingsFile) {
            $bak = Join-Path (Join-Path $logDir 'backups') ('settings_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '.json')
            New-Item -ItemType Directory -Path (Split-Path $bak) -Force | Out-Null
            Copy-Item $settingsFile $bak -Force
        }
        Save-SettingsJson (Sort-JsonObject $obj)
        $script:settings = $obj
        Write-UiLog 'settings saved'
    } catch {
        Set-Status ('Не удалось записать settings.json: ' + $_.Exception.Message) 'err'
        return
    }
    try {
        Stop-AllKit
        Start-Sleep -Milliseconds 600
        $bad = @(Start-AllKit)
        if ($bad.Count -gt 0) {
            Set-Status ('Сохранено. Не запустились: ' + ($bad -join ', ') + '. Смотрите «Управление».') 'warn'
        } else {
            Set-Status 'Сохранено. Сервисы перезапущены с новыми настройками.' 'ok'
        }
    } catch {
        Set-Status ('Сохранено, но сервисы не перезапустились: ' + $_.Exception.Message) 'warn'
    }
    Update-Services
})

$win.Add_Closing({
    if ($script:ttsWatch) { $script:ttsWatch.Stop() }
    if ($script:ttsTestTimer) { $script:ttsTestTimer.Stop() }
    if ($script:ttsPreviewTimer) { $script:ttsPreviewTimer.Stop() }
    if ($script:ttsPreviewJob) { Stop-Job $script:ttsPreviewJob -ErrorAction SilentlyContinue; Remove-Job $script:ttsPreviewJob -Force -ErrorAction SilentlyContinue }
    if ($script:ttsTestJob) { Stop-Job $script:ttsTestJob -ErrorAction SilentlyContinue; Remove-Job $script:ttsTestJob -Force -ErrorAction SilentlyContinue }
})

Write-UiLog 'settings window opened'
[void]$win.ShowDialog()
