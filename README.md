# Cifras para iPad

Versão para iPad do app **Cifras** (cifras e partituras para tocar ao vivo), recriada em Swift e
SwiftUI a partir do app Android. Uso pessoal: o app não vai para a App Store.

## Como o projeto está organizado

| Pasta | O que tem |
| --- | --- |
| `Packages/CifrasCore` | As regras do app, sem tela: acordes, transposição, capotraste, graus, leitura de texto de cifra, colunas, busca, desenhos de acordes. Tem testes. |
| `App` | As telas do iPad (SwiftUI). |
| `project.yml` | Descrição do projeto do Xcode. O GitHub gera o projeto com o XcodeGen; não é preciso Mac. |
| `.github/workflows/build.yml` | Compilação automática: testes no Linux e o arquivo `Cifras.ipa` num Mac do GitHub. |

## Como gerar o app (sem Mac)

A cada envio para o GitHub, a aba **Actions** do repositório roda os testes. Na `main` (e nos
pull requests), ela também gera o **Cifras.ipa**:

1. Abra **Releases** no repositório. Cada versão tem a sua, com o nome `v0.6.0-etapa6`, e o arquivo é `Cifras-0.6.0-etapa6.ipa`.
2. A release marcada como **Latest** é a da `main`; as marcadas como **Pre-release** vêm de PRs ainda não mesclados.
3. Dentro do app, **Configurações → Sobre** mostra a versão, a etapa e o número da compilação.

Para uma nova etapa, mude `App/version.txt` (linha 1 = versão, linha 2 = etapa).

Para gerar de novo sem mudar nada: **Actions → Compilar → Run workflow**.

Num repositório privado, o GitHub dá uma cota grátis por mês (cerca de 190 minutos de Mac). Se
ela acabar, a compilação fica parada até o mês seguinte; nada é cobrado.

## Como instalar no iPad (grátis, com Apple ID comum)

Sem conta paga de desenvolvedor, o app é assinado com um Apple ID gratuito. A assinatura **vence
a cada 7 dias**: depois disso o app não abre até ser renovado. Os dados do app continuam lá.

### Opção 1: Sideloadly (Windows, com cabo)

1. No Windows, instale o **iTunes** e o **iCloud** baixados do site da Apple (não os da Microsoft
   Store) e o **Sideloadly** ([sideloadly.io](https://sideloadly.io)).
2. Ligue o iPad no PC pelo cabo e toque em **Confiar** no iPad.
3. Abra o Sideloadly, arraste o `Cifras.ipa`, digite o Apple ID e clique em **Start**.
4. No iPad, ligue o **Modo de Desenvolvedor**: Ajustes → Privacidade e Segurança → Modo de
   Desenvolvedor (o iPad reinicia).
5. Ainda no iPad: Ajustes → Geral → VPN e Gerenciamento de Dispositivo → toque no seu Apple ID →
   **Confiar**.

Para renovar, repita o passo 3 com o mesmo arquivo antes dos 7 dias (o Sideloadly também tem
renovação automática pelo Wi-Fi com o PC ligado).

### Opção 2: SideStore (renova no próprio iPad)

O [SideStore](https://github.com/SideStore/SideStore) é instalado uma vez com a ajuda do PC e
depois renova os apps no próprio iPad, sem cabo. Siga o guia oficial do projeto para instalar e
depois abra o `Cifras.ipa` pelo SideStore. É a melhor opção para não ser pego de surpresa no
palco com o app vencido.

Limites do Apple ID gratuito: até 3 apps instalados assim por aparelho, e recursos como iCloud
(CloudKit) não ficam disponíveis.

## Desenvolvimento

- Regras: `swift test --package-path Packages/CifrasCore` (macOS ou Linux com Swift 6.2; no
  Windows, pelo Docker com a imagem `swift:6.2-noble`).
- Plano completo e contexto do app Android: no projeto do Claude.
