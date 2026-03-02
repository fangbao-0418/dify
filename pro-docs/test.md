```
./swaks --to 1197036595@qq.com \
      --from 13051605413@163.com \
      --server smtp.163.com:465 \
      --auth LOGIN \
      --auth-user 13051605413@163.com \
      --auth-password YVwV4y28zyr6FSLM \
      --tls   # 如果是 465 端口，通常用 --
      ```

      ```
      ./swaks --to 1197036595@qq.com \
      --from 13051605413@163.com \
      --server smtp.163.com:587 \
      --auth LOGIN \
      --auth-user 13051605413@163.com \
      --auth-password YVwV4y28zyr6FSLM \
      --tls
      ```



      ```
      EHLO your-hostname
MTMwNTE2MDU0MTNAMTYzLmNvbQ== WVZ3VjR5Mjh6eXI2RlNMTQ==
# 接下来输入 base64 编码的用户名和密码
# 先输入用户名（邮箱地址的 base64）
# 然后输入密码（授权码的 base64）
MAIL FROM:<13051605413@163.com>
RCPT TO:<1197036595@qq.com>
DATA
Subject: Test from openssl
Hello, this is a test email.
.
QUIT
      ```