-- Primeiro acesso de producao. O e-mail e a senha vem dos Secrets ADMIN_EMAIL e ADMIN_SENHA;
-- os dados de exemplo e a senha publica de db/seeds ficam somente em homologacao.
\getenv email ADMIN_EMAIL
\getenv senha ADMIN_SENHA

BEGIN;

WITH novo_usuario AS (
    INSERT INTO usuario (email, senha_hash, ativo)
    VALUES (lower(trim(:'email')), crypt(:'senha', gen_salt('bf', 10)), TRUE)
    RETURNING id
), novo_mecanico AS (
    INSERT INTO mecanico (usuario_id, nome, version)
    SELECT id, 'Administrador', 1 FROM novo_usuario
)
INSERT INTO usuario_escopo (usuario_id, escopo)
SELECT novo_usuario.id, escopo
FROM novo_usuario, unnest(ARRAY[
    'mecanicos:escrever',
    'clientes:ler', 'clientes:escrever',
    'veiculos:ler', 'veiculos:escrever',
    'os:ler', 'os:escrever',
    'orcamentos:ler', 'orcamentos:escrever', 'orcamentos:decidir',
    'servicos:ler', 'servicos:escrever',
    'estoque:ler', 'estoque:escrever', 'estoque:movimentar',
    'compras:ler', 'compras:escrever'
]) AS escopo;

-- A API nao tem cadastro de categorias, e pecas e insumos dependem delas.
INSERT INTO categoria (nome, ativa) VALUES
    ('Motor', TRUE),
    ('Lubrificantes', TRUE),
    ('Limpeza', TRUE);

COMMIT;
