# FretZero

Afinador de guitarra/baixo para telemóvel (Flutter, Android/iOS/Windows),
offline e sem contas. Interface em português (pt-PT), visual técnico e
minimalista de equipamento de estúdio/rack (escuro, plano, sem gradientes
nem sombras, tipos numéricos monoespaçados).

## Download (Android)

APK mais recente: [Releases](https://github.com/PedroSousa-dev13/fret_zero_mobile/releases/latest)
(`FretZero-1.0.7.apk`, Android 7.0 ou mais recente; build de sideload assinada
com o certificado de debug do Android).

## Capturas de ecrã

Capturas da versão Android num emulador Pixel 7 (Android 16), com a interface em português europeu, a afinação predefinida `Standard E` e definições por omissão; nenhum dado pessoal é mostrado.

**Ecrã principal** — barra de afinação, cordas numeradas, área de leitura e escala de cents, medidor de microfone e botão `Ouvir`:

![Ecrã principal do FretZero](docs/screenshots/principal.png)

**Modo de escuta** — estado `A ouvir`, indicador de microfone ativo e sugestão para tocar uma corda:

![Modo de escuta ativo](docs/screenshots/a-ouvir.png)

**Afinações** — presets de guitarra e baixo (6 a 9 cordas), filtros, favoritos e criação de afinações personalizadas:

![Lista de afinações predefinidas](docs/screenshots/afinacoes.png)

**Nova afinação** — editor de afinação personalizada com número de cordas, notas por corda e frequências calculadas:

![Editor de nova afinação](docs/screenshots/nova-afinacao.png)

**Definições** — referência A4, tolerância, notação (letras ou solfejo), frequência, sugestões e vibração/som:

![Painel de definições](docs/screenshots/definicoes.png)

## Funcionalidades

- Deteção pelo microfone (YIN, 28–400 Hz, janela de 128 ms atualizada a
  cada 32 ms, filtro passa-baixo de 700 Hz, correção de subharmónicos e
  estabilização consciente da confiança) com testes sintéticos de B0 a E4
  (≤ 3 cents, incluindo notas inarmónicas com ruído), plucks em decaimento
  sem oscilações nem saltos de oitava e verificação do processamento de
  blocos de áudio de vários tamanhos; no Android pede a captação sem
  processamento (`UNPROCESSED`) para evitar cancelamento de ruído/AGC do
  sistema quando o telemóvel o suporta
- Limiar de silêncio baixo (RMS filtrado 0,0015) para plucks suaves e cordas
  agudas com fundamental fraco, mantendo a rejeição de ruído branco/rosa/marrom
- Portão de ruído (`PitchNoiseGate`) no caminho do microfone: rejeita ruído
  branco/rosa/marrom, zumbido da rede (50/60 Hz e harmónicos), vozes e
  batidas antes de chegarem à agulha; durante uma nota mantém a última
  leitura limpa (sem saltos para subharmónicos nem chimes repetidos) e as
  cordas graves junto à rede (E1, F#1, A#1, B1) continuam legíveis
- A captação continua durante a nota de referência e o chime: o áudio da
  aplicação não pede foco de áudio no Android e mantém a sessão `playAndRecord`
  no iOS
- Cada corda fixada que entra na zona de afinação fica com o botão contornado
  a verde na barra de cordas durante a sessão (limpa ao mudar de afinação ou
  de A4)
- Afinações predefinidas: guitarra 6 (Standard E, Drop D, Eb, D Standard,
  Drop C, DADGAD, Open G), 7 (Standard B, Drop A), 8 (Standard F#, Drop E),
  9 (Standard C#) cordas; baixo 4 e 5 cordas; afinações personalizadas
  (4–9 cordas) com favoritos e filtros
- Seletor de cordas numeradas, da mais grave à mais aguda, com a 1.ª no
  lado agudo. O modo Auto acompanha a corda mais próxima da nota detetada.
  Com uma corda fixada, essa corda é o alvo único: mesmo muito desafinada,
  a leitura, a escala e a indicação apertar/afrouxar centram-se sempre nela
  e nunca saltam para outra corda.
- Leitura estável durante a cauda da nota: a agulha continua a acompanhar o
  decaimento até ao ponto de afinação, mantém-se lá enquanto o sinal é
  utilizável (sem saltos de corda ou de oitava) e quando a corda se perde
  no ruído a leitura termina de forma limpa, sem oscilar nem piscar; o som
  e a vibração de corda afinada tocam uma única vez por nota
- A escala mostra o desvio e a margem de tolerância.
- Nota de referência sintetizada (tom dedilhado) para a corda fixada/detetada
- Vibração e/ou som (chime) uma vez por nota ao entrar na zona de afinação
- Definições: referência A4 (430–450 Hz), tolerância (±1…15 cents),
  notação (letras/solfejo), mostrar Hz/sugestão
- Persistência local de definições, favoritos, afinações personalizadas e
  afinação ativa (`shared_preferences`)
- A captação para quando a aplicação deixa de estar visível. Para retomar,
  prime **Ouvir**.

## Desenvolvimento

```powershell
flutter pub get
flutter analyze                  # tem de ficar limpo
flutter test                     # testes de áudio, estado, persistência e interface
dart run tool/pitch_benchmark.dart  # comparativo antes/depois do motor de afinação
flutter run -d windows           # pré-visualização no PC
flutter build windows --debug    # build\windows\x64\runner\Debug\afinador.exe
flutter build apk --release      # build\app\outputs\flutter-apk\app-release.apk (debug-signed)
```

Notas: o APK de release usa a assinatura de debug (sem chave de loja
ainda); o build iOS precisa de macOS/Xcode. A calibração com guitarra real
num telemóvel está pendente — é o próximo passo natural.

Para detalhes de arquitetura, comandos e armadilhas, ver
[`AGENTS.md`](AGENTS.md).
