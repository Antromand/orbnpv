# orbnpv

Готовый стартовый набор для личной схемы `Hiddify Manager + 2 VPS + manual failover + selective routing`.

Что есть в репозитории:

- `stack/node/` - шаблон Docker Compose для одного узла Hiddify Manager
- `scripts/New-HiddifyNodeBundle.ps1` - генерация отдельного bundle для `edge-a` или `edge-b`
- `scripts/bootstrap-ubuntu-22.04.sh` - подготовка VPS с Ubuntu 22.04
- `scripts/deploy-hiddify.sh` - полный deploy одного bundle: bootstrap + compose + post-deploy
- `scripts/post-deploy-hiddify.sh` - финализация Hiddify в docker-режиме и автоматическая проверка сертификата
- `scripts/Build-SingBoxClientConfig.ps1` - генерация клиентских JSON-профилей с routing-правилами
- `scripts/Start-RulesAdmin.ps1` - запуск локальной веб-админки правил
- `admin/` - отдельная админка для списков сайтов и приложений
- `rules/` - списки доменов и приложений для smart routing
- `docs/` - пошаговые инструкции по серверу, клиентам, админке правил и ручному переключению
- `tests/` - smoke-tests для рендеринга клиентских профилей и rules admin API

Ограничения, зафиксированные в этом наборе:

- `Windows` - selective routing по доменам и процессам
- `Android` - selective routing по доменам и пакетам приложений
- `iOS` - только по доменам; настоящий per-app VPN без `MDM/supervision` не закладывается
- переключение на резервный узел делается вручную в клиенте

## Быстрый старт

`1. Подготовить DNS`
- `edge-a.<ваш-домен>` -> IP первого VPS
- `edge-b.<ваш-домен>` -> IP второго VPS

`2. В проекте сгенерировать bundle для каждого узла`

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\New-HiddifyNodeBundle.ps1 -NodeName edge-a -TargetDir .\deployments\edge-a
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\New-HiddifyNodeBundle.ps1 -NodeName edge-b -TargetDir .\deployments\edge-b
```

По умолчанию bundle фиксирует тег `v12.0.0`.
Если нужен другой тег, передайте `-ImageTag <tag>`.

`3. Скопировать bundle на VPS`
- на первый VPS: каталог `.\deployments\edge-a`
- на второй VPS: каталог `.\deployments\edge-b`

В рабочей директории на VPS должны лежать файлы:
- `.env`
- `docker.env`
- `docker-compose.yml`
- `bootstrap-ubuntu-22.04.sh`
- `deploy-hiddify.sh`
- `post-deploy-hiddify.sh`

`4. На VPS перейти в рабочую директорию`

```bash
cd /opt/orbnpv/edge-a
```

`5. Запустить полный deploy`

```bash
chmod +x ./*.sh
sudo ./deploy-hiddify.sh --ssh-port 22 --domain edge-a.<ваш-домен>
```

Скрипт сам делает:
- `bootstrap`
- `docker compose pull`
- `docker compose up -d`
- `post-deploy`
- проверку DNS-сертификата
- один ACME retry с очисткой состояния, если выпуск сломался
- вывод admin links

`6. Если bundle старый и docker compose падает с invalid reference format`

```bash
sed -i 's/\r$//' .env docker.env docker-compose.yml ./*.sh
chmod +x ./*.sh
sudo ./deploy-hiddify.sh --ssh-port 22 --domain edge-a.<ваш-домен>
```

`7. Получить admin links`
- обычно `deploy-hiddify.sh` печатает их сам
- если нужно получить повторно:

```bash
sudo docker compose exec -T hiddify bash -lc 'cd /opt/hiddify-manager && jq -r ".panel_links[]?" current.json'
```

`8. Первичная настройка в админке`
- открыть длинную ссылку `https://edge-a.<домен>/<proxy_root>/<uuid>/admin/`
- не использовать IP-ссылку
- не использовать корень домена как admin link
- в `Domains` оставить только нужный direct domain
- в `Proxies` оставить только `VLESS`, `Reality`, `TCP`, `Hysteria2`
- создать обычного пользователя
- взять subscription link / QR

`9. Импортировать subscription в Hiddify App`
- использовать ссылку пользователя, а не admin link

`10. Если нужен split routing, собрать локальный клиентский профиль`

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build-SingBoxClientConfig.ps1 `
  -Platform windows `
  -Mode smart `
  -InputPath .\exports\edge-a-base.json `
  -OutputPath .\rendered\edge-a-windows-smart.json
```

`11. Если нужен web UI для правил, запустить rules admin`

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Start-RulesAdmin.ps1
```

Подробности:

- [Deploy nodes](c:\my project\orbnpv\docs\01-deploy-nodes.md)
- [Client setup](c:\my project\orbnpv\docs\02-client-setup.md)
- [Failover runbook](c:\my project\orbnpv\docs\03-failover-runbook.md)
- [Rules admin](c:\my project\orbnpv\docs\04-rules-admin.md)
- [Architecture diagram](c:\my project\orbnpv\docs\05-architecture-diagram.md)
- [Simple architecture](c:\my project\orbnpv\docs\06-simple-architecture.md)
- [Simple network flow](c:\my project\orbnpv\docs\07-simple-network-flow.md)
- [Block diagram](c:\my project\orbnpv\docs\08-block-diagram.txt)
- [Very simple diagram](c:\my project\orbnpv\docs\09-very-simple-diagram.txt)
- [Step by step flow](c:\my project\orbnpv\docs\10-step-by-step-flow.txt)
- [Russian block diagram](c:\my project\orbnpv\docs\11-russian-block-diagram.txt)
