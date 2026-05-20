

DROP DATABASE IF EXISTS mini_social_network;
CREATE DATABASE mini_social_network
CHARACTER SET utf8mb4
COLLATE utf8mb4_unicode_ci;

USE mini_social_network;

-- =====================================================
-- 1. TABLES
-- =====================================================

CREATE TABLE users (
    user_id INT PRIMARY KEY AUTO_INCREMENT,
    username VARCHAR(50) NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_users_username UNIQUE (username),
    CONSTRAINT uq_users_email UNIQUE (email)
) ENGINE = InnoDB;

CREATE TABLE posts (
    post_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    like_count INT NOT NULL DEFAULT 0,
    comment_count INT NOT NULL DEFAULT 0,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_posts_like_count CHECK (like_count >= 0),
    CONSTRAINT chk_posts_comment_count CHECK (comment_count >= 0),

    CONSTRAINT fk_posts_users
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE = InnoDB;

CREATE TABLE comments (
    comment_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_comments_posts
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE,

    CONSTRAINT fk_comments_users
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE = InnoDB;

CREATE TABLE likes (
    like_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_likes_user_post UNIQUE (user_id, post_id),

    CONSTRAINT fk_likes_users
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,

    CONSTRAINT fk_likes_posts
        FOREIGN KEY (post_id)
        REFERENCES posts(post_id)
        ON DELETE CASCADE
        ON UPDATE CASCADE
) ENGINE = InnoDB;

CREATE TABLE friends (
    friendship_id INT PRIMARY KEY AUTO_INCREMENT,
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending',
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_friends_status CHECK (status IN ('pending', 'accepted')),
    CONSTRAINT chk_friends_not_self CHECK (user_id <> friend_id),

    CONSTRAINT fk_friends_users
        FOREIGN KEY (user_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE,

    CONSTRAINT fk_friends_friend
        FOREIGN KEY (friend_id)
        REFERENCES users(user_id)
        ON DELETE RESTRICT
        ON UPDATE CASCADE
) ENGINE = InnoDB;

CREATE TABLE post_logs (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    post_id INT,
    user_id INT,
    action_type VARCHAR(50) NOT NULL,
    old_content TEXT,
    action_date DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB;

CREATE TABLE system_logs (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    action_type VARCHAR(100) NOT NULL,
    message VARCHAR(255),
    action_date DATETIME DEFAULT CURRENT_TIMESTAMP
) ENGINE = InnoDB;

-- =====================================================
-- 2. INDEXES
-- =====================================================

-- Functional Unique Index: prevent A->B and B->A duplicate friendships
CREATE UNIQUE INDEX uq_friends_pair
ON friends (
    (LEAST(user_id, friend_id)),
    (GREATEST(user_id, friend_id))
);

CREATE FULLTEXT INDEX ft_posts_content
ON posts(content);

CREATE INDEX idx_posts_user_id ON posts(user_id);
CREATE INDEX idx_comments_post_id ON comments(post_id);
CREATE INDEX idx_comments_user_id ON comments(user_id);
CREATE INDEX idx_likes_post_id ON likes(post_id);
CREATE INDEX idx_likes_user_id ON likes(user_id);
CREATE INDEX idx_friends_user_id ON friends(user_id);
CREATE INDEX idx_friends_friend_id ON friends(friend_id);
CREATE INDEX idx_friends_status ON friends(status);

-- =====================================================
-- 3. TRIGGERS
-- =====================================================

DELIMITER //

-- Like count +1
CREATE TRIGGER trg_likes_after_insert
AFTER INSERT ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = like_count + 1
    WHERE post_id = NEW.post_id;
END //

-- Like count -1
CREATE TRIGGER trg_likes_after_delete
AFTER DELETE ON likes
FOR EACH ROW
BEGIN
    UPDATE posts
    SET like_count = GREATEST(like_count - 1, 0)
    WHERE post_id = OLD.post_id;
END //

-- Comment count +1
CREATE TRIGGER trg_comments_after_insert
AFTER INSERT ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = comment_count + 1
    WHERE post_id = NEW.post_id;
END //

-- Comment count -1
CREATE TRIGGER trg_comments_after_delete
AFTER DELETE ON comments
FOR EACH ROW
BEGIN
    UPDATE posts
    SET comment_count = GREATEST(comment_count - 1, 0)
    WHERE post_id = OLD.post_id;
END //

-- Audit deleted posts
CREATE TRIGGER trg_posts_before_delete
BEFORE DELETE ON posts
FOR EACH ROW
BEGIN
    INSERT INTO post_logs(post_id, user_id, action_type, old_content, action_date)
    VALUES(OLD.post_id, OLD.user_id, 'DELETE_POST', OLD.content, CURRENT_TIMESTAMP);
END //

-- Friendly error for duplicate reversed friend request
CREATE TRIGGER trg_friends_before_insert
BEFORE INSERT ON friends
FOR EACH ROW
BEGIN
    IF NEW.user_id = NEW.friend_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Không thể tự kết bạn với chính mình';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM friends
        WHERE LEAST(user_id, friend_id) = LEAST(NEW.user_id, NEW.friend_id)
          AND GREATEST(user_id, friend_id) = GREATEST(NEW.user_id, NEW.friend_id)
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lời mời hoặc quan hệ bạn bè đã tồn tại';
    END IF;
END //

DELIMITER ;

-- =====================================================
-- 4. STORED PROCEDURES
-- =====================================================

DELIMITER //

-- F01: Register user
CREATE PROCEDURE sp_register_user(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    IF p_username IS NULL OR TRIM(p_username) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Username không được rỗng';
    END IF;

    IF p_password IS NULL OR TRIM(p_password) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Password không được rỗng';
    END IF;

    IF p_email IS NULL OR TRIM(p_email) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Email không được rỗng';
    END IF;

    IF EXISTS (SELECT 1 FROM users WHERE username = p_username) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Username đã tồn tại';
    END IF;

    IF EXISTS (SELECT 1 FROM users WHERE email = p_email) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Email đã tồn tại';
    END IF;

    INSERT INTO users(username, password, email)
    VALUES(p_username, SHA2(p_password, 256), p_email);
END //

-- F02: Create post
CREATE PROCEDURE sp_create_post(
    IN p_user_id INT,
    IN p_content TEXT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_user_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng không tồn tại';
    END IF;

    IF p_content IS NULL OR TRIM(p_content) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nội dung bài viết không được rỗng';
    END IF;

    INSERT INTO posts(user_id, content)
    VALUES(p_user_id, p_content);
END //

-- F03: Like post
CREATE PROCEDURE sp_like_post(
    IN p_user_id INT,
    IN p_post_id INT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_user_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng không tồn tại';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM posts WHERE post_id = p_post_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bài viết không tồn tại';
    END IF;

    IF EXISTS (
        SELECT 1 FROM likes
        WHERE user_id = p_user_id
          AND post_id = p_post_id
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng đã thích bài viết này';
    END IF;

    INSERT INTO likes(user_id, post_id)
    VALUES(p_user_id, p_post_id);
END //

-- F03: Unlike post
CREATE PROCEDURE sp_unlike_post(
    IN p_user_id INT,
    IN p_post_id INT
)
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM likes
        WHERE user_id = p_user_id
          AND post_id = p_post_id
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng chưa thích bài viết này';
    END IF;

    DELETE FROM likes
    WHERE user_id = p_user_id
      AND post_id = p_post_id;
END //

-- Create comment
CREATE PROCEDURE sp_create_comment(
    IN p_user_id INT,
    IN p_post_id INT,
    IN p_content TEXT
)
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_user_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng không tồn tại';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM posts WHERE post_id = p_post_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bài viết không tồn tại';
    END IF;

    IF p_content IS NULL OR TRIM(p_content) = '' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Nội dung bình luận không được rỗng';
    END IF;

    INSERT INTO comments(post_id, user_id, content)
    VALUES(p_post_id, p_user_id, p_content);
END //

-- Delete comment
CREATE PROCEDURE sp_delete_comment(
    IN p_user_id INT,
    IN p_comment_id INT
)
BEGIN
    DECLARE v_owner_id INT;

    SELECT user_id
    INTO v_owner_id
    FROM comments
    WHERE comment_id = p_comment_id;

    IF v_owner_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bình luận không tồn tại';
    END IF;

    IF v_owner_id <> p_user_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Chỉ chủ bình luận mới được xóa';
    END IF;

    DELETE FROM comments
    WHERE comment_id = p_comment_id;
END //

-- F04: Send friend request
CREATE PROCEDURE sp_send_friend_request(
    IN p_user_id INT,
    IN p_friend_id INT
)
BEGIN
    IF p_user_id = p_friend_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Không thể tự kết bạn với chính mình';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_user_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người gửi không tồn tại';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE user_id = p_friend_id) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người nhận không tồn tại';
    END IF;

    IF EXISTS (
        SELECT 1 FROM friends
        WHERE LEAST(user_id, friend_id) = LEAST(p_user_id, p_friend_id)
          AND GREATEST(user_id, friend_id) = GREATEST(p_user_id, p_friend_id)
    ) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lời mời hoặc quan hệ bạn bè đã tồn tại';
    END IF;

    INSERT INTO friends(user_id, friend_id, status)
    VALUES(p_user_id, p_friend_id, 'pending');
END //

-- F05: Accept friend request
CREATE PROCEDURE sp_accept_friend_request(
    IN p_friendship_id INT,
    IN p_receiver_id INT
)
BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_friend_id INT;

    DECLARE EXIT HANDLER FOR NOT FOUND
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lời mời kết bạn không tồn tại';
    END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT status, friend_id
    INTO v_status, v_friend_id
    FROM friends
    WHERE friendship_id = p_friendship_id
    FOR UPDATE;

    IF v_friend_id <> p_receiver_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bạn không có quyền chấp nhận lời mời này';
    END IF;

    IF v_status <> 'pending' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Lời mời không còn ở trạng thái pending';
    END IF;

    UPDATE friends
    SET status = 'accepted'
    WHERE friendship_id = p_friendship_id;

    COMMIT;
END //

-- F05: Cancel request / unfriend
CREATE PROCEDURE sp_remove_friendship(
    IN p_user_id INT,
    IN p_friend_id INT
)
BEGIN
    DELETE FROM friends
    WHERE LEAST(user_id, friend_id) = LEAST(p_user_id, p_friend_id)
      AND GREATEST(user_id, friend_id) = GREATEST(p_user_id, p_friend_id);
END //

-- F07: Search posts by keyword
CREATE PROCEDURE sp_search_posts(
    IN p_keyword VARCHAR(255)
)
BEGIN
    SELECT 
        p.post_id,
        u.username,
        p.content,
        p.like_count,
        p.comment_count,
        p.created_at
    FROM posts p
    JOIN users u ON p.user_id = u.user_id
    WHERE MATCH(p.content) AGAINST(p_keyword IN NATURAL LANGUAGE MODE)
    ORDER BY p.created_at DESC;
END //

-- F08: User activity report
CREATE PROCEDURE sp_user_activity_report(
    IN p_user_id INT
)
BEGIN
    SELECT 
        u.user_id,
        u.username,
        COUNT(DISTINCT p.post_id) AS total_posts,
        IFNULL(SUM(p.like_count), 0) AS total_likes_received,
        IFNULL(SUM(p.comment_count), 0) AS total_comments_received,
        COUNT(DISTINCT c.comment_id) AS total_comments_written,
        COUNT(DISTINCT l.like_id) AS total_likes_given
    FROM users u
    LEFT JOIN posts p ON u.user_id = p.user_id
    LEFT JOIN comments c ON u.user_id = c.user_id
    LEFT JOIN likes l ON u.user_id = l.user_id
    WHERE u.user_id = p_user_id
    GROUP BY u.user_id, u.username;
END //

-- F09: Friend suggestion by mutual friends
CREATE PROCEDURE sp_suggest_friends(
    IN p_user_id INT
)
BEGIN
    WITH my_friends AS (
        SELECT 
            CASE
                WHEN user_id = p_user_id THEN friend_id
                ELSE user_id
            END AS friend_user_id
        FROM friends
        WHERE status = 'accepted'
          AND (user_id = p_user_id OR friend_id = p_user_id)
    ),
    friends_of_friends AS (
        SELECT
            CASE
                WHEN f.user_id = mf.friend_user_id THEN f.friend_id
                ELSE f.user_id
            END AS suggested_user_id,
            mf.friend_user_id AS mutual_friend_id
        FROM friends f
        JOIN my_friends mf
          ON f.user_id = mf.friend_user_id
          OR f.friend_id = mf.friend_user_id
        WHERE f.status = 'accepted'
    )
    SELECT
        u.user_id,
        u.username,
        COUNT(DISTINCT fof.mutual_friend_id) AS mutual_friend_count
    FROM friends_of_friends fof
    JOIN users u ON u.user_id = fof.suggested_user_id
    WHERE fof.suggested_user_id <> p_user_id
      AND fof.suggested_user_id NOT IN (
          SELECT friend_user_id FROM my_friends
      )
    GROUP BY u.user_id, u.username
    ORDER BY mutual_friend_count DESC, u.username ASC;
END //

-- F10: Delete own post safely
CREATE PROCEDURE sp_delete_post(
    IN p_user_id INT,
    IN p_post_id INT
)
BEGIN
    DECLARE v_owner_id INT;

    DECLARE EXIT HANDLER FOR NOT FOUND
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bài viết không tồn tại';
    END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT user_id
    INTO v_owner_id
    FROM posts
    WHERE post_id = p_post_id
    FOR UPDATE;

    IF v_owner_id <> p_user_id THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Chỉ chủ bài viết mới được xóa bài';
    END IF;

    -- likes/comments also have ON DELETE CASCADE.
    -- Manual delete is added for clear transaction control.
    DELETE FROM likes WHERE post_id = p_post_id;
    DELETE FROM comments WHERE post_id = p_post_id;
    DELETE FROM posts WHERE post_id = p_post_id;

    COMMIT;
END //

-- F11: Admin hard delete user safely
CREATE PROCEDURE sp_admin_delete_user(
    IN p_admin_note VARCHAR(255),
    IN p_user_id INT
)
BEGIN
    DECLARE v_user_exists INT DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        INSERT INTO system_logs(action_type, message)
        VALUES('DELETE_USER_FAILED', CONCAT('Rollback delete user_id = ', p_user_id));
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT COUNT(*)
    INTO v_user_exists
    FROM users
    WHERE user_id = p_user_id
    FOR UPDATE;

    IF v_user_exists = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Người dùng không tồn tại';
    END IF;

    DELETE FROM likes
    WHERE user_id = p_user_id;

    DELETE FROM comments
    WHERE user_id = p_user_id;

    DELETE FROM friends
    WHERE user_id = p_user_id
       OR friend_id = p_user_id;

    DELETE FROM likes
    WHERE post_id IN (
        SELECT post_id FROM posts WHERE user_id = p_user_id
    );

    DELETE FROM comments
    WHERE post_id IN (
        SELECT post_id FROM posts WHERE user_id = p_user_id
    );

    DELETE FROM posts
    WHERE user_id = p_user_id;

    DELETE FROM users
    WHERE user_id = p_user_id;

    INSERT INTO system_logs(action_type, message)
    VALUES('DELETE_USER_SUCCESS', CONCAT('Deleted user_id = ', p_user_id, '. Note: ', p_admin_note));

    COMMIT;
END //

DELIMITER ;

-- =====================================================
-- 5. VIEWS
-- =====================================================

CREATE VIEW v_user_profile AS
SELECT
    u.user_id,
    u.username,
    u.email,
    u.created_at,
    COUNT(DISTINCT p.post_id) AS total_posts,
    IFNULL(SUM(p.like_count), 0) AS total_likes_received,
    IFNULL(SUM(p.comment_count), 0) AS total_comments_received
FROM users u
LEFT JOIN posts p ON u.user_id = p.user_id
GROUP BY u.user_id, u.username, u.email, u.created_at;

CREATE VIEW v_post_detail AS
SELECT
    p.post_id,
    p.user_id,
    u.username,
    p.content,
    p.like_count,
    p.comment_count,
    p.created_at
FROM posts p
JOIN users u ON p.user_id = u.user_id;

CREATE VIEW v_post_real_stats AS
SELECT
    p.post_id,
    p.content,
    p.like_count AS stored_like_count,
    COUNT(DISTINCT l.like_id) AS real_like_count,
    p.comment_count AS stored_comment_count,
    COUNT(DISTINCT c.comment_id) AS real_comment_count
FROM posts p
LEFT JOIN likes l ON p.post_id = l.post_id
LEFT JOIN comments c ON p.post_id = c.post_id
GROUP BY p.post_id, p.content, p.like_count, p.comment_count;

CREATE VIEW v_friendships AS
SELECT
    f.friendship_id,
    f.user_id,
    u1.username AS user_username,
    f.friend_id,
    u2.username AS friend_username,
    f.status,
    f.created_at
FROM friends f
JOIN users u1 ON f.user_id = u1.user_id
JOIN users u2 ON f.friend_id = u2.user_id;

CREATE VIEW v_user_activity_report AS
SELECT
    u.user_id,
    u.username,
    COUNT(DISTINCT p.post_id) AS total_posts,
    IFNULL(SUM(p.like_count), 0) AS total_likes_received,
    IFNULL(SUM(p.comment_count), 0) AS total_comments_received
FROM users u
LEFT JOIN posts p ON u.user_id = p.user_id
GROUP BY u.user_id, u.username;

-- =====================================================
-- 6. SAMPLE DATA
-- =====================================================

CALL sp_register_user('loc', '123456', 'loc@gmail.com');
CALL sp_register_user('tran', '123456', 'tran@gmail.com');
CALL sp_register_user('nam', '123456', 'nam@gmail.com');
CALL sp_register_user('mai', '123456', 'mai@gmail.com');
CALL sp_register_user('huy', '123456', 'huy@gmail.com');
CALL sp_register_user('linh', '123456', 'linh@gmail.com');

CALL sp_create_post(1, 'Hello database trigger transaction. This is my first post.');
CALL sp_create_post(1, 'Today I learned MySQL stored procedure and trigger.');
CALL sp_create_post(2, 'Mini social network project with database centric design.');
CALL sp_create_post(3, 'Learning SQL index and full text search.');
CALL sp_create_post(4, 'Database project final exam practice.');

CALL sp_like_post(2, 1);
CALL sp_like_post(3, 1);
CALL sp_like_post(4, 1);
CALL sp_like_post(1, 3);
CALL sp_like_post(5, 3);

CALL sp_create_comment(2, 1, 'Good post!');
CALL sp_create_comment(3, 1, 'Very useful.');
CALL sp_create_comment(1, 3, 'Nice project.');
CALL sp_create_comment(4, 3, 'I like this database design.');

CALL sp_send_friend_request(1, 2);
CALL sp_accept_friend_request(1, 2);

CALL sp_send_friend_request(2, 3);
CALL sp_accept_friend_request(2, 3);

CALL sp_send_friend_request(3, 4);
CALL sp_accept_friend_request(3, 4);

CALL sp_send_friend_request(1, 5);
CALL sp_accept_friend_request(4, 5);

-- =====================================================
-- 7. ACCEPTANCE TESTS
-- =====================================================

-- Test F03: like_count auto update
SELECT * FROM v_post_real_stats;

-- Test F03 fail: duplicate like should fail
-- CALL sp_like_post(2, 1);

-- Test unlike
-- CALL sp_unlike_post(2, 1);
-- SELECT * FROM v_post_real_stats;

-- Test F04 fail: reversed friend duplicate should fail
-- CALL sp_send_friend_request(2, 1);

-- Test F04 fail: self friendship should fail
-- CALL sp_send_friend_request(1, 1);

-- Test F05: friend suggestion
CALL sp_suggest_friends(1);

-- Test F06: user profile
SELECT * FROM v_user_profile;

-- Test F07: full-text search
CALL sp_search_posts('database');

-- Test F08: user report
CALL sp_user_activity_report(1);

-- Test F10: delete own post
-- CALL sp_delete_post(1, 2);
-- SELECT * FROM post_logs;

-- Test F10 fail: not owner cannot delete
-- CALL sp_delete_post(2, 1);

-- Test F11: admin delete user
-- CALL sp_admin_delete_user('Test delete account', 6);

-- =====================================================
-- END OF PROJECT
-- =====================================================
