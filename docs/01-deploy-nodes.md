# Deploy nodes

Ниже один и тот же процесс для `edge-a` и `edge-b`.

`1. Подготовить DNS`
- `edge-a.<домен>` -> IP первого VPS
- `edge-b.<домен>` -> IP второго VPS

`2. В проекте сгенерировать bundle`

Пример для `edge-a`:

```powershell
pwsh -File .\scripts\New-HiddifyNodeBundle.ps1 `
  -NodeName edge-a `
  -TargetDir .\deployments\edge-a `
  -TimeZone Europe/Moscow
```

По умолчанию используется тег `v12.0.0`.
Если нужен другой тег:

```powershell
pwsh -File .\scripts\New-HiddifyNodeBundle.ps1 `
  -NodeName edge-a `
  -TargetDir .\deployments\edge-a `
  -ImageTag <tag>
```

`3. Проверить состав bundle`

В каталоге должны лежать:
- `.env`
- `docker.env`
- `docker-compose.yml`
- `bootstrap-ubuntu-22.04.sh`
- `deploy-hiddify.sh`
- `post-deploy-hiddify.sh`

`4. Скопировать bundle на VPS`
- скопировать на VPS один каталог bundle целиком, например `deployments\edge-a`
- рабочая директория может называться как угодно
- для Hiddify важны файлы bundle рядом со скриптом и `HIDDIFY_NODE_NAME` в `.env`

`5. На VPS перейти в рабочую директорию`

```bash
cd /opt/orbnpv/edge-a
```

`6. Запустить основной сценарий`

```bash
chmod +x ./*.sh
sudo ./deploy-hiddify.sh --ssh-port 22 --domain edge-a.<домен>
```

`7. Что делает deploy-hiddify.sh`
- запускает `bootstrap-ubuntu-22.04.sh`
- делает `docker compose pull`
- делает `docker compose up -d`
- запускает `post-deploy-hiddify.sh --domain edge-a.<домен>`
- фиксирует `package_mode=docker`
- выставляет домен
- проверяет, что сертификат содержит `DNS:edge-a.<домен>`
- если `acme.sh` сломан, один раз очищает ACME state и повторяет выпуск
- печатает admin links

`8. Если старый bundle и docker compose падает с invalid reference format`

```bash
sed -i 's/\r$//' .env docker.env docker-compose.yml ./*.sh
chmod +x ./*.sh
sudo ./deploy-hiddify.sh --ssh-port 22 --domain edge-a.<домен>
```

`9. Получить admin links`
- обычно `deploy-hiddify.sh` печатает их сам
- если нужно получить повторно:

```bash
sudo docker compose exec -T hiddify bash -lc 'cd /opt/hiddify-manager && jq -r ".panel_links[]?" current.json'
```

`10. Открыть админку`
- открывать только длинную admin link вида `https://edge-a.<домен>/<proxy_root>/<uuid>/admin/`
- не использовать IP-ссылку
- не ориентироваться на `https://edge-a.<домен>/` как на обычную главную страницу

`11. Первичная настройка в админке`
- завершить настройку администратора
- в `Domains` оставить только нужный direct domain
- удалить лишние домены: IP, `sslip.io`, временные decoy/reality-записи, если они мешают
- проверить, что панель и сертификат открываются без ошибок
- создать обычного пользователя для клиентских подписок

`12. В Proxies оставить только`
- `Hysteria2`
- `VLESS`
- `Reality`
- `TCP`

`13. Ручной fallback, если хотите пройти шаги по отдельности`

```bash
cd /opt/orbnpv/edge-a
sudo ./bootstrap-ubuntu-22.04.sh --ssh-port 22
sudo docker compose pull
sudo docker compose up -d
sudo ./post-deploy-hiddify.sh --domain edge-a.<домен>
```

`14. Полный сброс узла`

```bash
cd /opt/orbnpv/edge-a
sudo docker compose down
sudo rm -rf ./docker-data
sudo docker compose pull
sudo docker compose up -d
sudo ./post-deploy-hiddify.sh --domain edge-a.<домен>
```

После полного сброса:
- старые admin links становятся недействительными
- старые пользователи и subscription links тоже становятся недействительными
- bootstrap повторно запускать не нужно, если Docker уже установлен и `80/443` уже открыты

`15. Если хотите полностью вернуть эталонное состояние`
- заново скопировать свежий bundle на VPS
- снова выполнить:

```bash
cd /opt/orbnpv/edge-a
chmod +x ./*.sh
sudo ./deploy-hiddify.sh --ssh-port 22 --domain edge-a.<домен>
```

`16. Повторить для edge-b`
- для резервного узла повторить тот же процесс
- резервный узел должен быть полностью рабочим до первой проблемы на основном
