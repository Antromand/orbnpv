# Client setup

## Общая идея

- `edge-a` и `edge-b` импортируются в клиент как два отдельных профиля
- в обычной работе используется `edge-a`
- при проблемах вы руками переключаетесь на `edge-b`

## Windows

- установите `Hiddify App`
- импортируйте subscription или QR от `edge-a`
- включите `TUN mode`
- при необходимости экспортируйте базовый JSON-профиль и соберите локальный профиль:

```powershell
pwsh -File .\scripts\Build-SingBoxClientConfig.ps1 `
  -Platform windows `
  -Mode smart `
  -InputPath .\exports\edge-a-base.json `
  -OutputPath .\rendered\edge-a-windows-smart.json
```

Что делает этот профиль:

- домены из [proxy-domains.example.txt](c:\my project\orbnpv\rules\proxy-domains.example.txt) идут через VPN
- домены из [direct-domains.example.txt](c:\my project\orbnpv\rules\direct-domains.example.txt) идут напрямую
- процессы из [windows-app-rules.example.txt](c:\my project\orbnpv\rules\windows-app-rules.example.txt) идут через VPN

## Android

- установите `Hiddify App`
- импортируйте subscription или QR
- включите VPN/TUN режим
- при необходимости соберите профиль:

```powershell
pwsh -File .\scripts\Build-SingBoxClientConfig.ps1 `
  -Platform android `
  -Mode smart `
  -InputPath .\exports\edge-a-base.json `
  -OutputPath .\rendered\edge-a-android-smart.json
```

Что делает этот профиль:

- домены из `proxy-domains` идут через VPN
- домены из `direct-domains` идут напрямую
- пакеты из [android-app-rules.example.txt](c:\my project\orbnpv\rules\android-app-rules.example.txt) идут через VPN

## iPhone

- установите `Hiddify App`
- импортируйте subscription или QR
- используйте `smart`, `global` и `direct` как доменные режимы
- профиль можно собрать так:

```powershell
pwsh -File .\scripts\Build-SingBoxClientConfig.ps1 `
  -Platform ios `
  -Mode smart `
  -InputPath .\exports\edge-a-base.json `
  -OutputPath .\rendered\edge-a-ios-smart.json
```

Ограничение iOS:

- без `MDM/supervised device` здесь не обещается настоящий per-app VPN
- в этом репозитории для iOS настраиваются только доменные правила

## Режимы

- `smart` - только выбранные домены и приложения идут через VPN
- `global` - почти весь внешний трафик идет через VPN, но `direct-domains` остаются прямыми
- `direct` - внешний трафик идет напрямую

