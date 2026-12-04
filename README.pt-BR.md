# PredatorControl

<img src="app/icon-preview.png" width="128" alt="Ícone do PredatorControl">

[English](README.md) · **Português** · [Español](README.es.md)

O que o PredatorSense e o Acer Care Center fazem no Windows, para o **Acer Predator Helios 300
(PH315-53)** rodando macOS num Hackintosh: iluminação do teclado, ventoinhas, tecla turbo e saúde
da bateria, pela barra de menus. Sem pedir senha. (Antes se chamava PredatorRGB.)

### Desempenho e ventoinhas
- Perfis: **Silencioso** (curva de ventoinha personalizada), **Equilibrado** (automático do
  firmware, como no Windows) e **Turbo** (ventoinhas no máximo, tecla turbo acesa), além dos seus
  próprios perfis com velocidade fixa ou uma curva desenhada arrastando os pontos (ou com os
  botões de ajuste, que funcionam com o VoiceOver)
- A **tecla turbo** funciona: vai para um perfil e volta (Turbo por padrão), alterna entre os
  perfis ou não faz nada. Um aviso na tela mostra o nome do perfil
- Segurança: com velocidades personalizadas, se a CPU chegar a 95 °C as ventoinhas vão ao máximo
  até ela ficar abaixo de 85 °C. Se o app fechar ou travar, o driver devolve as ventoinhas ao automático
- Leitura de rotação e temperatura, com gráficos da última hora
- Temperatura da CPU na barra de menus e notificação se a CPU ficar muito quente (opcionais)

### Iluminação do teclado
- Uma cor para todas as zonas ou uma cor por zona
- Efeitos do teclado (firmware): Respiração, Neon, Onda, Deslizante, Zoom (velocidade, brilho, direção)
- Efeitos animados (gerados pelo app): Arco-íris, Onda arco-íris, Ciclo de cores, Respiração com
  várias cores, Estroboscópio, Polícia, Aurora, Fogo, Vela, Oceano, Pôr do sol, Lâmpada de lava,
  Batimento cardíaco, Scanner, Brilhos, Pingue-pongue, Medidor de CPU, Medidor de bateria, Hora do dia
- Efeitos de música (macOS 14.2+): espectro, pulso do grave, arco-íris na batida, medidor de volume.
  Reagem a qualquer som tocando no Mac. O macOS pede a permissão de **Gravação de Áudio do Sistema**
  só na primeira vez que você escolhe um deles; o áudio é analisado na hora e nunca é salvo
- Predefinições, que podem ser ligadas aos perfis de desempenho
- Leve: os modos estático e do teclado mandam um comando só e usam 0% de CPU; as animações só
  mandam as zonas que mudaram, com taxa de quadros ajustável

### Bateria
- **Limitar a carga a 80%** (modo de saúde da bateria da Acer): ligado na tomada por muito tempo,
  a bateria fica em 80% e o notebook funciona pelo carregador, o que reduz o desgaste
- Calibração da bateria guiada
- Carga, capacidade máxima comparada com a original e temperatura

### Automações
- Perfil pela fonte de energia (por exemplo, Silencioso na bateria e Equilibrado no carregador)
- Perfil enquanto um app estiver aberto (por exemplo, Turbo enquanto um jogo ou o Xcode estiver aberto)
- Teclado apagado quando inativo ou quando a tela repousa; brilho menor na bateria

### E também
- Um menu de verdade na barra de menus (leituras, perfis, predefinições de iluminação,
  Ajustes… ⌘,) e uma janela de Ajustes com os painéis Geral, Iluminação, Desempenho, Automações,
  Bateria e Sobre
- O ícone da barra de menus pode ser ocultado; abra o app de novo pela pasta Aplicativos para
  chegar aos Ajustes
- Funciona com o app Atalhos e scripts por URLs, por exemplo
  `open predatorcontrol://profile/Quiet`, `predatorcontrol://turbo`,
  `predatorcontrol://lights/off`, `predatorcontrol://lights/<nome da predefinição>`
- Em inglês, português (Brasil) e espanhol (segue o idioma do sistema)
- Reaplica a iluminação e o perfil ao iniciar sessão e depois do repouso
- Ferramenta de linha de comando `predatorctl`

Testado em: **Predator PH315-53, macOS 26 (Tahoe), OpenCore**. Outros notebooks Acer
Predator/Nitro com teclado de 4 zonas que tenham a mesma interface WMI devem funcionar: o driver
procura a interface, não o nome do modelo. Abra uma issue com o seu modelo e o resultado.

## Como funciona

Os notebooks Acer expõem esses recursos por interfaces WMI no ACPI (GUID de jogos
`7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56`, GUID da bateria `79772EC5-04B1-4BFD-843C-61E7F77B6CC9`,
GUID de eventos `676AA15E-6A47-4D9F-A2CC-1E6D18D14026`). O macOS não tem suporte a WMI, então:

- O **`PredatorWMI.kext`** se conecta ao dispositivo WMI do ACPI (`PNP0C14`) cuja tabela `_WDG`
  lista esses GUIDs, encontra os métodos em tempo de execução (sem patch de DSDT), repassa o evento
  da tecla turbo ao app e oferece um cliente pequeno. Ele só aceita uma lista fechada de métodos:
  iluminação, sensores, modos e velocidades das ventoinhas, saúde e calibração da bateria e uma
  consulta só de leitura dos perfis da plataforma. Overclock e o resto são recusados. Um vigia
  devolve as ventoinhas ao automático se o programa que definiu velocidades personalizadas parar
  de responder ou fechar.
- O **PredatorControl.app** (SwiftUI, barra de menus) e o **`predatorctl`** (linha de comando)
  enviam os comandos.

## Requisitos

- macOS 13 ou posterior, Intel (x86_64)
- SIP com **Kext Signing desativado** (kext sem assinatura). A maioria dos Hackintosh já tem isso,
  por exemplo `csr-active-config` = `03000000`. Confira com `csrutil status`.

## Instalação

Baixe a versão mais recente (ou compile, veja abaixo), abra o Terminal nessa pasta e rode:

```
sudo ./install.sh
```

Depois:

1. **Ajustes do Sistema → Privacidade e Segurança → Segurança**: clique em **Permitir** para a
   extensão de sistema PredatorWMI (ou "desenvolvedor desconhecido").
2. **Reinicie.**
3. Abra o **PredatorControl** pela pasta Aplicativos. O ícone (uma tecla com um brilho) aparece na
   barra de menus.
4. Opcional: em **Ajustes → Geral**, ative **Abrir ao iniciar sessão**.

Atualizando do PredatorRGB: o instalador remove o app e o comando antigos, e a sua iluminação e
as predefinições são mantidas.

O driver fica em `/Library/Extensions`, não na sua EFI, então nunca mexe no config do OpenCore.
Atualizar o driver exige permitir de novo e reiniciar; atualizar o app, não.

### Desinstalar

```
sudo ./uninstall.sh
```

e reinicie. Se algum dia o driver impedir o boot normal, entre no Modo Seguro e apague
`/Library/Extensions/PredatorWMI.kext`.

### Alternativa: injetar pelo OpenCore (avançado)

Você também pode copiar o `PredatorWMI.kext` para `EFI/OC/Kexts` e adicioná-lo em `Kernel → Add`
(`ExecutablePath` `Contents/MacOS/PredatorWMI`, `PlistPath` `Contents/Info.plist`). Assim não é
preciso aprovar nada, mas um erro no `config.plist` pode impedir o boot: guarde um backup da EFI.

## Linha de comando

```
predatorctl info                                  # estado (só leitura)
predatorctl static 255 0 0                        # todas as zonas em vermelho
predatorctl static 0 0 255 2                      # zona 2 em azul
predatorctl zones 255,0,0 0,255,0 0,0,255 160,0,255
predatorctl effect 3 5 100                        # onda, velocidade 5, brilho 100
predatorctl effect 1 4 100 1 0 255 0              # respiração verde
predatorctl off
predatorctl sensors                               # rotação das ventoinhas e temperaturas
predatorctl fans auto|max
predatorctl battery                               # estado do limite de carga e da calibração
predatorctl battery limit on|off                  # parar de carregar em 80%
predatorctl battery calibrate on|off
```

Modos: 1 respiração, 2 neon, 3 onda, 4 deslizante, 5 zoom.
Direção: 1 da direita para a esquerda, 2 da esquerda para a direita. A cor vale para respiração,
deslizante e zoom. Velocidades personalizadas e perfis ficam só no app: o driver devolve as
ventoinhas ao automático assim que o programa que as definiu fecha.

## Compilar

Requer o Xcode (headers do Kernel.framework e Swift).

```
make
```

Gera `build/PredatorWMI.kext`, `build/PredatorControl.app` e `build/predatorctl`.

## Bem-vindo ao clube

Se você está lendo isto, provavelmente já faz parte do clube: a GPU dedicada do seu PH315-53
queimou, o notebook gamer foi rebaixado a "PC de trabalho" e, num
momento de fé, você pensou: *"já que não dá mais pra jogar, que pelo menos vire um Mac"*.

A GPU pode ter morrido, mas **o RGB não pode morrer**. Ele é o último sinal de vida do gamer que
existe aí dentro. E como todo mundo sabe que RGB dá mais FPS, o seu notebook continua firme como
um legítimo **gamer de trabalho**: planilha no ultra, e-mail a 144 Hz e call com a iluminação no
máximo.

Seja bem-vindo ao clube.

## Créditos

Os protocolos WMI vêm de projetos do Linux, baseados no driver `acer-wmi` do kernel:
[acer-predator-turbo-and-rgb-keyboard-linux-module](https://github.com/JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module),
de JafarAkhondali e colaboradores (iluminação), o driver `acer-wmi` oficial do kernel (ventoinhas
e sensores) e o [acer-wmi-battery](https://github.com/frederik-h/acer-wmi-battery), de Frederik
Harwath (saúde da bateria). Nenhum código foi copiado; este projeto usa a licença GPL.

## Licença

GPL-3.0. Veja [LICENSE](LICENSE).

Sem garantia: o app conversa com o controlador do notebook pelo ACPI, usando os mesmos comandos
do PredatorSense e do Acer Care Center, com limites de segurança. O uso é por sua conta e risco.
