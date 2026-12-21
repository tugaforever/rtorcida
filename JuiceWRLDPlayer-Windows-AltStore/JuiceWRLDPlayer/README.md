# Instalar no iPhone pelo Windows (uso pessoal)

Este fluxo não publica nada na App Store. A compilação iOS é feita por um runner macOS do GitHub Actions e o AltStore Classic assina/instala o IPA no seu iPhone com uma conta Apple gratuita.

## 1. Guardar o projeto no GitHub

Crie um repositório **privado** no GitHub e envie os ficheiros desta pasta (incluindo `.github/workflows/ios-ipa.yml`). Não envie música pessoal ao repositório; a app começa sem músicas.

No GitHub, abra **Actions → Build iPhone IPA for AltStore → Run workflow**. Quando terminar, abra a execução e descarregue o artefacto `JuiceWRLDPlayer-unsigned-ipa`. Extraia o ZIP do artefacto para obter `JuiceWRLDPlayer-unsigned.ipa`.

O GitHub compila o projeto num runner macOS. O IPA que sai desse job é intencionalmente não assinado; o AltStore/AltServer aplica a assinatura gratuita associada ao seu Apple ID durante a instalação. A utilização de runners macOS pode consumir quotas/minutos ou estar sujeita a cobrança do GitHub conforme o tipo de conta/repositório.

## 2. Instalar o AltStore Classic

1. Instale iTunes no Windows e ligue o iPhone por USB. Confirme **Confiar neste computador** no iPhone.
2. Siga o [guia oficial de instalação do AltStore no Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows): instale AltServer, inicie-o como administrador e escolha **Install AltStore** para o iPhone. Use o seu Apple ID; o AltStore informa que as credenciais são enviadas à Apple.
3. No iPhone, ative **Definições → Privacidade e Segurança → Modo de Programador** se essa opção estiver disponível e aceite confiar no perfil de programador criado para o seu Apple ID.
4. Transfira o `.ipa` para o iPhone (por iCloud Drive, OneDrive ou ligação local). Na app Ficheiros, abra/partilhe o IPA com AltStore; ou no AltStore vá a **My Apps** e use o botão `+` para selecionar o IPA.
5. Mantenha AltServer aberto no PC e o iPhone na mesma rede Wi-Fi (ou ligado por USB) para renovar a instalação. Com conta gratuita, as apps sideloaded expiram após 7 dias e têm de ser atualizadas/renovadas pelo AltStore. A Apple limita a três apps sideloaded ativas.

## Problemas

- Se o job falhar, consulte os logs do GitHub Actions e corrija a compilação antes de importar o IPA.
- Se o AltStore recusar o IPA como formato inválido, o empacotamento precisa de ajuste; este fluxo ainda não foi executado num runner macOS nesta sessão.
- O projeto Swift continua sem ter sido compilado aqui, pois o ambiente atual é Windows. O workflow cria um IPA para validação no runner remoto, mas a instalação só deve ser considerada concluída depois de esse job passar e o AltStore abrir a app no iPhone.
