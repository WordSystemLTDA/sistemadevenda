# Delivery no aplicativo

## Cancelamento operacional de qualquer pagamento (14/10/2026)

Cancelar Venda aceita pedidos Pix MP, Cartao MP e formas comuns, antes ou depois
do pagamento. O menu usa o pedido ja carregado para abrir o dialogo, sem exigir
uma nova consulta online; senha Admin e motivo obrigatorio continuam validados.
Nenhum recebimento, item ou pagamento do Mercado Pago e apagado ou estornado.

Com o sincronizador ativo, a solicitacao entra atomicamente na fila SQLite
existente como `cancelar_delivery`, sem impressao, com UUID imutavel. O envio
inicial espera ate 1,5s; sem resposta confirmada, o pedido fica oculto no aparelho
e a solicitacao aparece em Envio dos pedidos para sincronizar ao reconectar.
A senha recusada vira conflito, exibe a recusa e permite nova autorizacao;
uma consulta seguinte restaura o pedido. A solicitacao offline permanece sujeita
a validacao da API, sem declarar cancelamento remoto confirmado antes do recibo.

O registro da fila guarda somente `autorizacao_cancelamento`: HMAC-SHA256 com
chave UTF-8 `senha.trim()` e mensagem JSON UTF-8
`['cancelar_delivery', UUID, empresa, usuario, idPedido]`, todos os elementos
strings. A API42 usa JSON sem escapes de Unicode/barras e confere a prova contra
a senha Admin configurada. A prova fica vinculada a essa operacao e pedido;
senha em texto puro nao entra na fila. `crypto`3.0.7, ja existente transitivamente,
foi declarado diretamente sem atualizar versao.

O recibo exige `protocolo:1`, o mesmo `id_operacao`, `sucesso:true`, `idDelivery`,
`status:'Cancelado'` e `cancelamento_operacional:true`. Resposta perdida conserva
UUID/prova/dados para replay idempotente. Tombstones permanecem depois do ACK,
filtrando cache antigo, notificacoes otimistas e respostas de consulta em voo.
Preparos antigos da API/LAN associados ao mesmo pedido nao sao retomados;
seus registros originais continuam preservados. Outros pedidos e as guardas
de pagamento/preparo mantem o fluxo existente.

Validacao:174 testes Flutter unicos aprovados, incluindo19 novos de SQLite,
reconexao/resposta perdida, HMAC comum com PHP, cache/concorrencia, senha recusada,
preparo/LAN e dialogos320/1180px. Analyze dos10 Dart alterados sem apontamentos.
Nenhuma API real, venda, pagamento ou impressao fisica foi acionada. Publicar
API42 compativel e recompilar/reiniciar o app.

## Pix e crédito no aplicativo do garçom (29/12/2026)

Publique os arquivos `sincronizacao/operacoes.php` e `sincronizacao/delivery.php`
da API 51 antes de distribuir o app. Uma API anterior recusa a operação
`delivery_cobranca`. A atualização usa as tabelas existentes.

Ao escolher Pix ou crédito do Mercado Pago (5 e 6) ou C6 Bank (7 e 8), o app
sincroniza os itens do rascunho com o mesmo identificador da fila local.
O recibo devolve o ID do Delivery. O status continua `Rascunho Aplicativo`,
sem envio ao preparo. O app consulta o saldo atual antes de abrir o banco.
Se a resposta se perder, retome o mesmo pedido em **No aparelho**. A API
devolve o recibo da operação já registrada sem repetir os produtos.

O Pix abre o QR Code automaticamente. O crédito do Mercado Pago abre o
formulário do cartão e o crédito C6 abre o fluxo C6 Pay. A baixa exige
aprovação do banco e aceita cada comprovante uma única vez. Em mesa e
comanda, a tela aguarda até quatro segundos pelo envio de itens pendentes
antes de decidir se pode oferecer as formas integradas.

## Pagamento online no Delivery (29/12/2026)

A API 51 mostra as cobranças obrigatórias de Pix e crédito do Mercado Pago
(tipos 5 e 6) e do C6 Bank (7 e 8) na primeira etapa ativa da empresa.
O pedido precisa estar com status `Pendente` ou `Aguardando`. O painel inclui
`pending`, `unknown`, `processing`, `in_process`, `action_required`,
`authorized` e `rejected`. A lista e os detalhes informam a situação da cobrança.
Cancelamentos, recusas, estornos e contestações continuam fora do painel.

O botão **Preparar**, a seleção em lote e a impressão ficam bloqueados até
a API confirmar `pagamento_online_status=approved` e `pagamento_online_liberado=true`.
O servidor exige que o valor pago cubra o total do pedido. A opção Pagar Depois
e lançamentos locais não substituem essa confirmação. O operador não pode
receber manualmente nem mudar a forma de pagamento, mesmo após a aprovação.

A consulta periódica atualiza o pedido na tela. Uma cópia Wi-Fi não substitui
o pedido oficial. A API de vendas mantém o filtro de exibição separado das
validações de preparo e de impressão. Para ativar o fluxo, publicar os arquivos
`listar_opcoes.php`, `acoes_pedido.php` e `mudar_status_delivery.php` em
`api_restaurantes_venda/api51/delivery/` e atualizar o aplicativo.

## Fluxo

- Inicio > Delivery: etapas cadastradas em `opcoes_carrossel`, contadores,
  pesquisa por pedido/cliente/telefone, periodo comercial e tipo de entrega.
- Celular: carrossel com uma etapa por vez. Tablet: duas ou tres colunas conforme
  a largura. Listas preservadas durante atualizacoes e em falhas de conexao.
- Novo pedido: entrega, retirada ou consumo local; selecao/cadastro de cliente,
  selecao/cadastro de endereco, taxa configurada e observacao.
- Cardapio e carrinho existentes, com contexto separado por pedido Delivery.
  Finalizar adiciona os produtos ao pedido e retorna ao carrossel. Nao recebe
  pagamento nem muda a etapa automaticamente.
- Avancar respeita a ordem configurada, recebimento antecipado/no final,
  selecao de entregador e tipo de impressao da etapa de destino.
- Detalhes: produtos e complementos, endereco, pagamentos, contato telefonico,
  novos produtos, recebimento parcial e reimpressao.
- O troco é exclusivo do dinheiro. As formas integradas exigem conexão,
  permissão do usuário e comprovante de aprovação do banco.

## Integracao

`ServicoDelivery` usa a API de venda configurada no aplicativo, atualmente
`/sistema/apis_restaurantes/api_restaurantes_venda/api51/`, com empresa e usuario
da sessao. Em Online usa a hospedagem; em Local usa o servidor configurado.
As consultas de enderecos podem usar o cache offline e sao renovadas pela API.

Em 08/10/2026, `enderecos_clientes/listar_por_cliente.php` Online retornava
HTTP 500 porque `api_desktop/1.0.01/funcoes/taxa_entrega.php` nao estava publicado.
A API39 agora acompanha `funcoes/taxa_entrega.php`, reutilizando o desktop
quando presente e oferecendo o mesmo calculo quando ausente. A listagem
mantem os enderecos da mesma empresa/cliente, prioriza o marcado como padrao
e conserva dados de bairro, cidade e taxa. A tela seleciona esse endereco;
falha na consulta passa a aparecer junto da secao de enderecos, com tentativa
pelo botao Atualizar, em vez de informar que nao existe endereco cadastrado.

Publicar o pacote `build/correcoes/api39_endereco_padrao_delivery_20261008.zip`
na hospedagem, preservando a estrutura de pastas, e atualizar o aplicativo.
O pacote inclui o helper e os recebimentos que calculam taxa na API39.
Nao substitui `conexao.php`, nao altera cadastros nem cria estrutura de banco.

Endpoints principais: `delivery/listar_opcoes.php`, `listar_opcoes_por_id.php`,
`inserir.php`, `inserir_produtos.php`, `mudar_status_delivery.php`,
`pagar_pedido.php`, `finalizar_pedido_delivery.php` e `cardapio/listar_por_id.php`.
O cadastro aplica a taxa por `cardapio/editar_tipo_de_entrega_cliente.php` antes
de abrir o cardapio. A configuracao considera taxa fixa/bairro e diferenca de
horario calculada pelo servidor.

Impressao usa a fila persistente do aplicativo (`Server.enviarImpressoes`),
com os destinos dos produtos e o endereco selecionado. Reimpressao fica no menu
dos detalhes. Mudanca de etapa pode acionar mensagens automaticas ja configuradas
no servidor, como acontece no desktop.

As APIs antigas nao oferecem chave de idempotencia para cadastro, insercao de
produtos ou pagamento. Nao ha repeticao automatica de POST. Em resposta incerta,
conferir o pedido/recebimentos antes de repetir. Trocas de etapa revalidam o pedido
antes e depois da alteracao, mas nao substituem controle transacional no servidor.

## Escopo

O fluxo operacional mobile nao inclui os paineis administrativos do desktop:
configuracao de etapas, emissao fiscal, mensagens manuais em massa, clonagem,
cancelamento integral e gerenciamento de pedidos online em espera. Esses recursos
continuam disponiveis no desktop. Os botoes de voz permanecem inalterados.

## Validacao

`flutter analyze` e `flutter test`. Os testes em `test/modulos/delivery` verificam
contratos sem gravar no banco real, saldo/troco, bloqueios, corrida de consultas,
mudanca de etapa e layouts de celular/tablet. Capturas opcionais usam os mesmos
parametros `CAPTURAR_TELAS` e `FONTE_TESTE` dos demais testes visuais.

Na correcao de enderecos de 08/10/2026 passaram 64 testes Flutter de Delivery,
retomada offline e cadastro de clientes. O teste PHP de publicacao executa a
listagem sem helper desktop e confere endereco padrao/alternativo, pesquisa,
isolamento por cliente/empresa e calculos de taxa identicos ao modo Local.
Analise Dart e lint dos seis PHP aprovados; suites PHP de catalogo e
sincronizacao em publicacao isolada tambem aprovadas.

Homologar no estabelecimento: cliente/endereco reais de teste, novo pedido,
preparo, pagamento parcial/completo, entregador, conclusao e impressao fisica.
Os testes automatizados nao efetuam vendas nem imprimem na cozinha real.

## Envio imediato ao finalizar (09/10/2026)

O novo Delivery continua sendo salvo em SQLite antes do envio. A confirmacao
agora inicia a fila imediatamente e aguarda ate 1,2 segundo pelo recibo daquele
pedido ou pelo ACK valido do PC. Com resposta rapida, a tela retorna depois do
recebimento, reduzindo a passagem visivel por **No aparelho**. Expirar essa
espera nao cancela o HTTP, nao descarta o pedido e nao cria uma segunda venda;
a fila existente continua sincronizando. O pedido so participa de Aguardando
depois do recebimento pela API ou pelo PC.

Reconciliacoes de preparos antigos passam depois dos novos envios. A lista
recebida e mostrada antes da consulta auxiliar de configuracao terminar. Uma
notificacao tardia de um ID local ja concluido na API nao o recoloca em
**No aparelho**, preservando o retrato de Preparo quando sua etapa ainda
aguarda reconciliacao. Delivery conserva impressao ao iniciar o preparo;
Mesa e Comanda conservam suas regras existentes.

Validacao: 149 testes de sincronizacao, fila offline, recebimento LAN,
finalizacao, etapas, impressao e telas passaram. As novas verificacoes cobrem
API rapida, HTTP ainda em voo depois da espera curta, reconciliacao lenta,
ACK Wi-Fi sem confirmacao financeira, configuracao lenta e notificacao tardia.
Analise Dart dos arquivos alterados sem apontamentos. Este ajuste altera
somente o aplicativo mobile; requer recompilar/recarregar `sistemadevenda`.

## Carregamento ao retornar da finalizacao (09/10/2026)

Ao retornar ao Delivery ou solicitar uma atualizacao, o indicador de espera
comeca imediatamente, inclusive quando existe uma consulta anterior na fila.
Os pedidos existentes permanecem visiveis. Abas vazias mostram o indicador
**Atualizando pedidos…** ate a resposta atual chegar; so depois uma etapa
realmente vazia apresenta **Nenhum pedido nesta etapa**. Atualizacoes periodicas
em segundo plano conservam o comportamento discreto existente.

O indicador termina assim que a lista e aplicada ou a consulta falha. Uma falha
conserva os pedidos anteriores e mostra o aviso existente para tentar novamente.
O teste visual reproduz uma espera de tres segundos, a retirada da aba local
vazia com preservacao da selecao em Aguardando e uma falha na consulta seguinte.
Outro teste verifica o carregamento antes de uma consulta agrupada iniciar.
