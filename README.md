# Переводчик (Dolmetscher)

iPhone-приложение: слушает немецкую речь и сразу говорит перевод на русском в наушники.
Модель: `gpt-realtime-translate` (OpenAI), около $0,034 за минуту.

## Как пользоваться

1. Вставить ключ OpenAI в настройках (один раз). Скопировать на Mac, потом вставить на iPhone:
   `printf %s "$OPENAI_API_KEY" | pbcopy`
2. Вставить наушники, нажать «Старт», держать iPhone ближе к собеседнику.
3. «Стоп» договаривает последнюю фразу и выключается. Само выключается через час.

Нужен интернет. При слабой связи задержка сильно растёт.

## Установка на iPhone

    xcodegen generate
    xcodebuild -project Dolmetscher.xcodeproj -scheme Dolmetscher -destination 'platform=iOS,name=Vlad' \
      -derivedDataPath build -allowProvisioningUpdates build
    xcrun devicectl device install app --device Vlad build/Build/Products/Debug-iphoneos/Dolmetscher.app

Подпись бесплатная (Personal Team), поэтому через 7 дней приложение перестаёт открываться: поставить заново теми же командами.

## Проверка перевода без телефона

Как запустить, написано в начале `tools/check/main.swift`.
